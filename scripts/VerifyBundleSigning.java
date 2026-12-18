import java.io.InputStream;
import java.io.OutputStream;
import java.security.CodeSigner;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.Locale;
import java.util.jar.JarFile;

class VerifyBundleSigning {
    public static void main(String[] args) throws Exception {
        if (args.length != 2 || !args[1].matches("[0-9a-f]{64}")) {
            throw new IllegalArgumentException("Expected bundle and lowercase certificate SHA-256");
        }
        try (JarFile jar = new JarFile(args[0], true)) {
            var entries = jar.entries();
            var seen = new java.util.HashSet<String>();
            int checked = 0;
            while (entries.hasMoreElements()) {
                var entry = entries.nextElement();
                var name = entry.getName();
                if (!seen.add(name)) throw new SecurityException("Duplicate ZIP entry");
                String upper = name.toUpperCase(Locale.ROOT);
                if (entry.isDirectory() || upper.matches("META-INF/(MANIFEST\\.MF|[^/]+\\.(SF|RSA|DSA|EC))")) continue;
                try (InputStream input = jar.getInputStream(entry)) {
                    input.transferTo(OutputStream.nullOutputStream()); // triggers JAR digest verification
                }
                CodeSigner[] signers = entry.getCodeSigners();
                if (signers == null || signers.length != 1) {
                    throw new SecurityException("Missing or ambiguous entry signer: " + name);
                }
                byte[] cert = signers[0].getSignerCertPath().getCertificates().get(0).getEncoded();
                String fingerprint = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert));
                if (!fingerprint.equals(args[1])) throw new SecurityException("Bundle signer differs from expected");
                checked++;
            }
            if (checked == 0 || !seen.contains("base/manifest/AndroidManifest.xml"))
                throw new SecurityException("Bundle has no signed Android base payload");
            System.out.printf("BUNDLE_SIGNING_IDENTITY_VERIFIED entries=%d cert_sha256=%s%n", checked, args[1]);
        }
    }
}
