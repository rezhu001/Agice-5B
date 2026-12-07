import java.lang.reflect.Field;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;
import java.util.StringJoiner;

/** Standalone app_process helper for the Android 12 Ethernet Binder API. */
public final class AgiceEthernet {
    private static final String USAGE =
        "inspect IFACE | apply IFACE EXPECTED_IP/PREFIX GATEWAY_OR_DASH DNS_CSV_OR_DASH | https HOST";

    static InetAddress ipv4(String value) throws Exception {
        String[] parts = value.split("\\.", -1);
        if (parts.length != 4) throw new IllegalArgumentException("Expected IPv4");
        byte[] bytes = new byte[4];
        for (int i = 0; i < 4; i++) {
            if (!parts[i].matches("0|[1-9][0-9]{0,2}") || Integer.parseInt(parts[i]) > 255) {
                throw new IllegalArgumentException("Invalid IPv4 address");
            }
            bytes[i] = (byte) Integer.parseInt(parts[i]);
        }
        return InetAddress.getByAddress(bytes);
    }

    private static Field field(Object value, String name) throws Exception {
        Field result = value.getClass().getDeclaredField(name);
        result.setAccessible(true);
        return result;
    }

    private static void checkHttps(String host) throws Exception {
        if (!host.matches("[A-Za-z0-9.-]+")) throw new IllegalArgumentException("Expected a DNS host");
        HttpURLConnection c = (HttpURLConnection) new URL("https://" + host + "/").openConnection();
        try {
            c.setConnectTimeout(5000);
            c.setReadTimeout(5000);
            c.setInstanceFollowRedirects(false);
            c.setRequestMethod("HEAD");
            int status = c.getResponseCode();
            System.out.println("HTTPS " + host + " status=" + status);
            if (status < 200 || status >= 400) {
                throw new IllegalStateException("Expected a successful response or redirect");
            }
        } finally {
            c.disconnect();
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length == 2 && "https".equals(args[0])) {
            checkHttps(args[1]);
            return;
        }
        boolean apply = args.length == 5 && "apply".equals(args[0]);
        if (!(apply || (args.length == 2 && "inspect".equals(args[0])))) {
            throw new IllegalArgumentException(USAGE);
        }
        String iface = args[1];
        if (!iface.matches("[A-Za-z0-9_.-]{1,15}")) throw new IllegalArgumentException("Invalid interface");
        Class<?> api = Class.forName("android.net.IEthernetManager");
        Object binder = Class.forName("android.os.ServiceManager")
            .getMethod("getService", String.class).invoke(null, "ethernet");
        Object service = Class.forName("android.net.IEthernetManager$Stub")
            .getMethod("asInterface", Class.forName("android.os.IBinder")).invoke(null, binder);
        if (service == null) throw new IllegalStateException("No Ethernet service");
        Object config = api.getMethod("getConfiguration", String.class).invoke(service, iface);
        if (config == null) throw new IllegalStateException("No configuration for " + iface);
        Class<?> type = config.getClass();
        String assignment = String.valueOf(type.getMethod("getIpAssignment").invoke(config));
        System.out.println("assignment=" + assignment);
        if (!"STATIC".equals(assignment)) {
            if (apply) throw new IllegalStateException("Refusing to change a non-static interface");
            return;
        }

        Object st = type.getMethod("getStaticIpConfiguration").invoke(config);
        Object link = field(st, "ipAddress").get(st);
        if (link == null) throw new IllegalStateException("Missing static address");
        InetAddress address = (InetAddress) link.getClass().getMethod("getAddress").invoke(link);
        if (address.getAddress().length != 4) throw new IllegalStateException("Only static IPv4 is supported");
        String cidr = address.getHostAddress() + "/" + link.getClass().getMethod("getPrefixLength").invoke(link);
        Field gateway = field(st, "gateway");
        InetAddress oldGateway = (InetAddress) gateway.get(st);
        @SuppressWarnings("unchecked")
        List<InetAddress> servers = (List<InetAddress>) field(st, "dnsServers").get(st);
        StringJoiner dns = new StringJoiner(",");
        for (InetAddress server : servers) dns.add(server.getHostAddress());
        System.out.println("address=" + cidr);
        System.out.println("gateway=" + (oldGateway == null ? "-" : oldGateway.getHostAddress()));
        System.out.println("dns=" + (servers.isEmpty() ? "-" : dns.toString()));
        if (!apply) return;
        if (!cidr.equals(args[2])) throw new IllegalArgumentException("The static address does not match");
        if (oldGateway != null && oldGateway.getAddress().length != 4) {
            throw new IllegalStateException("IPv6 gateway cannot be restored by this tool");
        }
        for (InetAddress server : servers) {
            if (server.getAddress().length != 4) throw new IllegalStateException("IPv6 DNS present");
        }

        InetAddress nextGateway = "-".equals(args[3]) ? null : ipv4(args[3]);
        List<InetAddress> nextDns = new ArrayList<>();
        if (!"-".equals(args[4])) {
            for (String ip : args[4].split(",", -1)) nextDns.add(ipv4(ip));
        }
        gateway.set(st, nextGateway);
        servers.clear();
        servers.addAll(nextDns);
        type.getMethod("setStaticIpConfiguration", st.getClass()).invoke(config, st);
        api.getMethod("setConfiguration", String.class, type).invoke(service, iface, config);
        System.out.println("Update requested. Reconnect and inspect the stored values.");
    }
}
