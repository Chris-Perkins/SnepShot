set -eu
umask 077

label="SnepShot Local Code Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"
directory="$HOME/Library/Application Support/SnepShot/Signing"
identity_file="$directory/identity"
bundle_id="local.snepshot.app"

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

lookup_identity() {
    /usr/bin/security find-identity -p codesigning "$keychain" | /usr/bin/awk -v label="\"$label\"" 'index($0, label) && length($2) == 40 {print $2}' | /usr/bin/sort -u
}

create_identity() {
    /usr/bin/security find-certificate -c "$label" "$keychain" >/dev/null 2>&1 && fail "The SnepShot certificate exists but its private key is unavailable. Check your login Keychain."
    temporary=$(mktemp -d)
    trap 'rm -f "$temporary/key.pem" "$temporary/cert.pem" "$temporary/identity.pem" "$temporary/profile.cnf"; rmdir "$temporary"' EXIT
    trap 'exit 1' HUP INT TERM
    cat > "$temporary/profile.cnf" <<PROFILE
[req]
distinguished_name = subject
prompt = no
x509_extensions = signing
[subject]
CN = $label
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
PROFILE
    /usr/bin/openssl req -new -newkey rsa:3072 -nodes -x509 -sha256 -days 3650 -batch -config "$temporary/profile.cnf" -keyout "$temporary/key.pem" -out "$temporary/cert.pem"
    cat "$temporary/cert.pem" "$temporary/key.pem" > "$temporary/identity.pem"
    /usr/bin/security import "$temporary/identity.pem" -k "$keychain" -f pemseq -x -T /usr/bin/codesign
}

setup_identity() {
    if [ ! -f "$identity_file" ]; then
        mkdir -p "$directory"
        if [ -z "$(lookup_identity)" ]; then create_identity; fi
        fingerprint=$(lookup_identity)
        [ "$(printf '%s' "$fingerprint" | wc -c | tr -d ' ')" = 40 ] || fail "Expected one SnepShot code signing identity in the login Keychain."
        printf '%s\n' "$fingerprint" > "$identity_file"
    fi
    read -r fingerprint < "$identity_file"
    printf '%s\n' "$fingerprint" | grep -Eq '^[0-9A-Fa-f]{40}$' || fail "Invalid SnepShot signing fingerprint."
    [ "$(lookup_identity)" = "$fingerprint" ] || fail "The original SnepShot signing identity is unavailable. Restore it in your login Keychain before updating."
}

requirement() {
    /usr/bin/codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'
}

verify_app() {
    /usr/bin/codesign --verify --strict -R="identifier \"$bundle_id\" and certificate leaf = H\"$fingerprint\"" "$1"
    case "$(requirement "$1")" in
        *"anchor H\""*|*"certificate leaf = H\""*) ;;
        *) fail "The build has no stable certificate-based designated requirement." ;;
    esac
}

setup_identity
case "$1" in
    setup) printf '%s\n' "SnepShot signing identity is ready." ;;
    sign)
        /usr/bin/codesign --force --sign "$fingerprint" --keychain "$keychain" --timestamp=none --entitlements Resources/SnepShot.entitlements "$2"
        verify_app "$2"
        ;;
    verify) verify_app "$2" ;;
    preflight)
        verify_app "$2"
        if [ -e "$3" ]; then
            /usr/bin/codesign --verify --strict -R="identifier \"$bundle_id\"" "$3"
            if /usr/bin/codesign -dvv "$3" 2>&1 | grep -q '^Signature=adhoc$'; then
                printf '%s\n' "Migrating from ad hoc signing. macOS may require one more recording approval."
            else
                verify_app "$3"
                /usr/bin/codesign --verify --strict -R="$(requirement "$3")" "$2"
            fi
        fi
        ;;
    compare)
        verify_app "$2"
        verify_app "$3"
        /usr/bin/codesign --verify --strict -R="$(requirement "$2")" "$3"
        /usr/bin/codesign --verify --strict -R="$(requirement "$3")" "$2"
        ;;
    *) fail "Use setup, sign, verify, or compare." ;;
esac
