function choice(value, label) { return {value: value, label: label}; }
function fields(section, wifi, personal) {
    if (section === 0) return [
        {key: "connection.autoconnect-priority", label: "Connection priority", help: "Prefer higher numbers when several saved networks are available. Use 0 for normal priority.", fallback: "0"}
    ];
    if (section === 1 && personal) return [
        {key: "802-11-wireless-security.key-mgmt", label: "Security mode", help: "Use the mode supported by your router. WPA3 requires a compatible router and adapter.", choices: [choice("wpa-psk", "WPA / WPA2 Personal"), choice("sae", "WPA3 Personal")], fallback: "wpa-psk"}
    ];
    if (section === 2 || section === 3) {
        const ip = section === 2 ? "ipv4" : "ipv6";
        const v6 = section === 3;
        const methods = [choice("auto", "Automatic"), choice("manual", "Manual"), choice("link-local", "Local link only"), choice("disabled", "Disabled")];
        if (v6) methods.splice(1, 0, choice("dhcp", "Automatic (DHCP only)"));
        return [
            {key: ip + ".method", label: "Address setup", help: "Automatic works for most networks. Manual needs an assigned address. Disabled and Local link only clear saved addresses and DNS for this protocol.", choices: methods, fallback: "auto"},
            {key: ip + ".addresses", label: "Addresses", help: "Include a prefix after each address. Separate multiple addresses with commas.", placeholder: v6 ? "2001:db8::10/64" : "192.168.1.20/24", fallback: ""},
            {key: ip + ".gateway", label: "Gateway", help: "The router used to reach other networks. Leave blank to use the network default.", placeholder: v6 ? "2001:db8::1" : "192.168.1.1", fallback: ""},
            {key: ip + ".ignore-auto-dns", label: "Use custom DNS only", help: "Ignore DNS servers supplied by this network.", kind: "bool", fallback: "no"},
            {key: ip + ".dns", label: "DNS servers", help: "Servers that look up website names. Separate addresses with commas.", placeholder: v6 ? "2606:4700:4700::1111" : "1.1.1.1, 9.9.9.9", fallback: ""},
            {key: ip + ".dns-search", label: "Search domains", help: "Optional suffixes for local names, such as office.example. Separate with commas.", fallback: ""},
            {key: ip + ".never-default", label: "Local network only", help: "Keep internet traffic on another connection.", kind: "bool", fallback: "no"},
            {key: ip + ".route-metric", label: "Route priority", help: "Lower numbers are preferred for traffic. Use −1 to let the system choose.", fallback: "-1"}
        ].concat(v6 ? [{key: "ipv6.ip6-privacy", label: "Address privacy", help: "Temporary addresses make it harder to track this device across connections.", choices: [choice("-1", "System default"), choice("0", "Off"), choice("1", "Prefer public address"), choice("2", "Prefer temporary address")], fallback: "-1"}] : []);
    }
    if (section === 4) {
        const kind = wifi ? "802-11-wireless" : "802-3-ethernet";
        return [
            {key: kind + ".cloned-mac-address", label: "Device address", help: "Choose which hardware address this connection uses. Stable keeps a consistent private address.", choices: [choice("", "System default"), choice("preserve", "Keep current"), choice("permanent", "Hardware address"), choice("stable", "Stable private address"), choice("random", "New random address")], fallback: ""},
            {key: kind + ".mtu", label: "Maximum packet size (MTU)", help: "Leave at 0 for automatic. Change only if your network requires a specific size.", fallback: "0"}
        ].concat(wifi ? [
            {key: kind + ".ssid", label: "Network name (SSID)", help: "The name broadcast by the router. Changing this points the saved connection to a different network.", fallback: ""},
            {key: kind + ".hidden", label: "Hidden network", help: "Look for this network even when it does not broadcast its name.", kind: "bool", fallback: "no"},
            {key: kind + ".band", label: "Wi-Fi band", help: "Automatic lets the adapter choose. A fixed band limits which access points it can use.", choices: [choice("", "Automatic"), choice("bg", "2.4 GHz"), choice("a", "5 GHz")], fallback: ""},
            {key: kind + ".powersave", label: "Power saving", help: "May reduce power use, with a possible effect on responsiveness.", choices: [choice("0", "System default"), choice("1", "Keep current"), choice("2", "Off"), choice("3", "On")], fallback: "0"}
        ] : []);
    }
    return [];
}
