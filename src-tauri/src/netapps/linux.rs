//! Linux: traffic per program from `ss`, the kernel's socket list with each TCP connection's byte counters.
//!
//! Without extra rights `ss` names the owner of your own sockets only, and UDP has no counters: what other
//! accounts move, and HTTP/3, is not seen. The dashboard shows it as "Other".
#![cfg_attr(not(target_os = "linux"), allow(dead_code))]

use super::Conn;

/// A peer on this computer, by a loopback address or by one of its own: that traffic never touches the
/// network, and the interface totals the apps are compared with do not count it.
fn on_this_computer(local: &str, peer: &str) -> bool {
    let host = |end: &str| end.rsplit_once(':').map_or(String::new(), |(host, _)| host.to_string());
    ["127.", "[::1]", "[::ffff:127."].iter().any(|own| peer.starts_with(own)) || host(local) == host(peer)
}

/// Parses `ss -tinpH`: a line per connection (`ESTAB 0 0 local peer users:(("curl",pid=7,fd=5))`), followed
/// by an indented line with its counters. Connections of other accounts carry no `users:` and are left out.
pub fn parse(text: &str) -> Vec<Conn> {
    let mut out = Vec::new();
    let mut socket: Option<(u32, String, String)> = None;
    for line in text.lines() {
        if !line.starts_with(char::is_whitespace) {
            socket = owner(line);
            continue;
        }
        let Some((pid, name, ends)) = socket.take() else { continue };
        let count = |key: &str| line.split_whitespace().find_map(|f| f.strip_prefix(key)?.parse::<u64>().ok());
        // `bytes_acked` for kernels before 4.19, which do not count what was sent.
        let tx = count("bytes_sent:").or_else(|| count("bytes_acked:")).unwrap_or(0);
        let rx = count("bytes_received:").unwrap_or(0);
        if rx + tx > 0 {
            out.push(Conn { pid, name, key: format!("{pid} {ends}"), rx, tx, socks: 1 });
        }
    }
    out
}

/// The process of a connection line and its two ends, unless both are on this computer.
fn owner(line: &str) -> Option<(u32, String, String)> {
    let (columns, users) = line.split_once("users:((\"")?;
    let mut last = columns.split_whitespace().rev();
    let (peer, local) = (last.next()?, last.next()?);
    if on_this_computer(local, peer) {
        return None;
    }
    // The name may hold spaces; the pid follows its closing quote.
    let (name, rest) = users.split_once("\",pid=")?;
    let pid = rest.split(|c: char| !c.is_ascii_digit()).next()?.parse().ok()?;
    Some((pid, name.to_string(), format!("{local} {peer}")))
}

/// The file name of a program's path, which the kernel marks when an update replaced the file.
fn file_name(exe: &str) -> Option<&str> {
    exe.trim_end_matches(" (deleted)").rsplit('/').next().filter(|n| !n.is_empty())
}

#[cfg(target_os = "linux")]
pub fn ss() -> Option<&'static str> {
    static SS: std::sync::OnceLock<Option<&'static str>> = std::sync::OnceLock::new();
    *SS.get_or_init(|| {
        ["/usr/bin/ss", "/bin/ss", "/usr/sbin/ss", "/sbin/ss", "/run/current-system/sw/bin/ss"]
            .into_iter()
            .find(|p| std::path::Path::new(p).is_file())
    })
}

#[cfg(target_os = "linux")]
pub fn snapshot() -> Option<Vec<Conn>> {
    // A failed run is no reading: the previous counters stay.
    crate::tools::run_ok(ss()?, &["-tinpH"], 5).map(|t| parse(&t))
}

/// The program `pid` runs, by its file name: browser helpers that rename themselves stay one program.
#[cfg(target_os = "linux")]
pub fn app_name(pid: u32, fallback: &str) -> String {
    let exe = std::fs::read_link(format!("/proc/{pid}/exe")).ok();
    exe.as_deref().and_then(|p| file_name(&p.to_string_lossy()).map(str::to_string)).unwrap_or_else(|| fallback.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = concat!(
        "ESTAB     0 0 192.168.1.14:58955 17.57.144.102:443 users:((\"firefox\",pid=812,fd=19))\n",
        "\t bbr wscale:1,10 bytes_sent:4539 bytes_acked:4540 bytes_received:4711 segs_out:9\n",
        "ESTAB     0 0 127.0.0.1:39860 127.0.0.1:28471 users:((\"node\",pid=7,fd=22))\n",
        "\t bytes_sent:5558 bytes_received:257\n",
        "ESTAB     0 0 192.168.1.14:40100 192.168.1.14:8765 users:((\"python3\",pid=8,fd=3))\n",
        "\t bytes_sent:7000 bytes_received:7000\n",
        "ESTAB     0 0 [2001:db8::2]:50000 [2001:db8::9]:443 users:((\"Web Content\",pid=900,fd=4),(\"Web Content\",pid=901,fd=4))\n",
        "\t cubic bytes_acked:300 bytes_received:20\n",
        "ESTAB     0 0 192.168.1.14:22 192.168.1.9:40000\n",
        "\t cubic bytes_sent:9999 bytes_received:9999\n",
        "CLOSE-WAIT 1 0 10.0.0.2:41000 10.0.0.3:80 users:((\"curl\",pid=31,fd=5))\n",
        "\t cubic rto:204\n",
    );

    #[test]
    fn connections_are_read_with_their_owner_and_counters() {
        let c = parse(SAMPLE);
        assert_eq!(
            c.iter().map(|c| (c.pid, c.name.as_str(), c.rx, c.tx)).collect::<Vec<_>>(),
            [(812, "firefox", 4711, 4539), (900, "Web Content", 20, 300)],
            "connections within this computer, other accounts and those without counters are left out"
        );
        assert_eq!(c[0].key, "812 192.168.1.14:58955 17.57.144.102:443");
    }

    #[test]
    fn a_program_is_named_after_its_file() {
        assert_eq!(file_name("/usr/lib/firefox/firefox"), Some("firefox"));
        assert_eq!(file_name("/opt/google/chrome/chrome (deleted)"), Some("chrome"));
        assert_eq!(file_name(""), None);
    }
}
