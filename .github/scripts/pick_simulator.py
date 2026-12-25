"""Prints the UDID of an iPhone simulator that runs the current SDK's iOS version.

Prefers the 393 pt wide iPhones the design is measured on.
"""
import json
import subprocess


def output(*command: str) -> str:
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def main() -> None:
    sdk = output("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version").strip()
    runtimes = json.loads(output("xcrun", "simctl", "list", "devices", "available", "--json"))["devices"]
    phones = [
        # Newer runtimes than the SDK may be installed for other Xcode versions: they are the last choice.
        ((".iOS-" + sdk.replace(".", "-")) in runtime, device["name"] in ("iPhone 16", "iPhone 15"), device["udid"])
        for runtime, devices in runtimes.items()
        if ".iOS-" in runtime
        for device in devices
        if device["name"].startswith("iPhone")
    ]
    if not phones:
        raise SystemExit("No iPhone simulator is available")
    print(max(phones)[2])


main()
