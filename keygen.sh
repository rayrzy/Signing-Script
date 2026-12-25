#!/bin/bash

# Keys are written straight to the destination directory
destination_dir="vendor/private/keys"

# Default subject (privacy-friendly)
# No real location/email, safe for public release
default_subject="/C=ID/ST=Unknown/L=Unknown/O=PrivateBuild/OU=ROMDev/CN=CustomROM/emailAddress=noreply@example.invalid"

# List of key types
key_types=(
    releasekey platform shared media networkstack verity
    testkey bluetooth verifiedboot nfc
)

# Only generate keys that do not exist yet; existing keys are never touched
missing=()
for key_type in "${key_types[@]}"; do
    pk8="$destination_dir/$key_type.pk8"
    pem="$destination_dir/$key_type.x509.pem"
    if [[ -f "$pk8" && -f "$pem" ]]; then
        continue
    elif [[ -f "$pk8" || -f "$pem" ]]; then
        echo "Error: '$key_type' is incomplete in $destination_dir. Restore it from your backup."
        exit 1
    fi
    missing+=("$key_type")
done

if [ ${#missing[@]} -eq 0 ]; then
    echo "All keys already exist in '$destination_dir', keeping them."
else
    # Check if make_key exists and is executable
    if [ ! -x ./development/tools/make_key ]; then
        echo "Error: make_key tool not found or not executable at ./development/tools/make_key"
        exit 1
    fi

    # Ask the user if they want to use the default subject line
    read -r -p "Use default privacy-friendly subject line? '$default_subject' (y/n): " use_default

    if [ "$use_default" = "y" ]; then
        subject="$default_subject"
    else
        echo "Enter your subject details (avoid using personal info!):"
        read -r -p "Country Shortform (C): " C
        read -r -p "State/Province (ST): " ST
        read -r -p "Location/City (L): " L
        read -r -p "Organization (O): " O
        read -r -p "Organizational Unit (OU): " OU
        read -r -p "Common Name (CN): " CN
        # Email is forced to a safe placeholder
        emailAddress="noreply@example.invalid"

        subject="/C=$C/ST=$ST/L=$L/O=$O/OU=$OU/CN=$CN/emailAddress=$emailAddress"
    fi

    mkdir -p "$destination_dir"

    # Generate keys
    for key_type in "${missing[@]}"; do
        echo "Generating key: $key_type"
        echo | ./development/tools/make_key "$destination_dir/$key_type" "$subject"

        if [[ ! -f "$destination_dir/$key_type.pk8" || ! -f "$destination_dir/$key_type.x509.pem" ]]; then
            echo "Error: Key files for '$key_type' were not generated properly."
            exit 1
        fi
    done
fi

# Write keys.mk
printf "PRODUCT_DEFAULT_DEV_CERTIFICATE := %s/releasekey\n" "$destination_dir" > "$destination_dir/keys.mk"

# Generate BUILD.bazel
cat > "$destination_dir/BUILD.bazel" <<EOF
filegroup(
    name = "android_certificate_directory",
    srcs = glob([
        "*.pk8",
        "*.pem",
    ]),
    visibility = ["//visibility:public"],
)
EOF

# Secure permissions for private keys
chmod 600 "$destination_dir"/*.pk8
chmod 644 "$destination_dir"/*.pem
chmod 755 "$destination_dir"

# Generate the one-shot build + sign script
cat > release.sh <<'EOF'
#!/bin/bash
# Usage: ./release.sh <codename | lunch-combo> [zip-name]
cd "$(dirname "$0")" || exit 1
device="$1"
name="${2%.zip}"
if [ -z "$device" ]; then
    echo "Usage: ./release.sh <codename | lunch-combo> [zip-name]"
    exit 1
fi
set --

keys="vendor/private/keys"
source build/envsetup.sh
backup=()
if [[ "$device" == *-* ]]; then
    lunch "$device" || exit 1
elif type breakfast >/dev/null 2>&1; then
    breakfast "$device" || exit 1
else
    lunch "aosp_$device-userdebug" || exit 1
fi
# --backup only exists on LineageOS-based trees
type breakfast >/dev/null 2>&1 && backup=(--backup=true)

# Reminder about the keys.mk line in the device tree
codename=$(get_build_var TARGET_DEVICE)
if grep -rqsE '^[^#]*vendor/private/keys/keys\.mk' device/*/"$codename"; then
    echo "Note: keys.mk is ACTIVE in the $codename device tree (comment it out for this flow)."
else
    echo "Note: keys.mk is not active in device/*/$codename (expected for this flow)."
fi

m target-files-package otatools || exit 1
croot

target=$(ls -t "$OUT"/obj/PACKAGING/target_files_intermediates/*-target_files*.zip | head -n 1)
[ -f "$target" ] || { echo "target_files zip not found"; exit 1; }

sign_target_files_apks -o -d "$keys" \
    "$target" "$OUT/signed-target_files.zip" || exit 1

out_zip="$OUT/${name:-$TARGET_PRODUCT-$(date +%Y%m%d)-signed}.zip"

ota_from_target_files -k "$keys/releasekey" --block "${backup[@]}" \
    "$OUT/signed-target_files.zip" "$out_zip" || exit 1

echo "Done: $out_zip"
EOF
chmod +x release.sh
echo "Build and sign with: ./release.sh <codename> [zip-name]"
echo "IMPORTANT: Backup your private keys (*.pk8) securely!"
