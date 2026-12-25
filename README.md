# Signing Script

A script to set up a signing environment for Android builds by generating the necessary keys.

## How to Use

1. Run the script in your root build directory:

    ```bash
    bash <(curl -s https://raw.githubusercontent.com/rayrzy/Signing-Script/main/keygen.sh)
    ```

2. Provide the certificate details when prompted and confirm.

### Prepare Your Device Tree

In your `device.mk` or `common.mk` file in the device tree, add:

```makefile
# Keys
$(call inherit-product, vendor/private/keys/keys.mk)
```

Then build as usual. The build is signed with your keys and tagged `dev-keys`.

## Release-keys Build

The script also creates `release.sh` in the build root. Comment out the `keys.mk` line in your device tree, then run it instead of `make bacon`:

```bash
./release.sh <codename>                # <target>-<date>-signed.zip
./release.sh <codename> MyRom-v1       # MyRom-v1.zip
./release.sh aosp_<codename>-user      # explicit lunch combo
```

The output is written to `out/target/product/<codename>/`.

Running `keygen.sh` again keeps existing keys and only creates missing ones. Never commit `vendor/private/keys` to a public repository.

## Compatibility

Written with Android 10 in mind. APEX keys are not generated, and newer Android versions may need extra keys such as `sdk_sandbox`.
