#!/usr/bin/env python3
"""Provision a Smart Customer Firestore user profile.

Uses Firebase Admin SDK / Application Default Credentials. Never commit service
account credentials. See docs/SECURITY_RBAC.md for setup and examples.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import firebase_admin
from firebase_admin import firestore


PROJECT_ID = "smart-customer-ecc66"
VALID_ROLES = {"admin", "operator", "viewer"}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--uid", required=True, help="Exact Firebase Authentication UID")
    parser.add_argument("--email", required=True, help="Email from Firebase Authentication")
    parser.add_argument("--name", required=True, help="Display name")
    parser.add_argument("--role", required=True, choices=sorted(VALID_ROLES))
    parser.add_argument(
        "--device-id",
        action="append",
        default=[],
        help="Camera/device ID; repeat for multiple devices (operators only)",
    )
    parser.add_argument(
        "--confirm",
        action="store_true",
        help="Actually write the profile; without this flag the script only previews",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if not args.uid.strip() or not args.email.strip() or not args.name.strip():
        print("UID, email, and name must not be blank.", file=sys.stderr)
        return 2
    if args.role != "operator" and args.device_id:
        print("--device-id is only valid for the operator role.", file=sys.stderr)
        return 2

    profile = {
        "uid": args.uid.strip(),
        "email": args.email.strip(),
        "name": args.name.strip(),
        "role": args.role,
        "active": True,
        "allowedDeviceIds": sorted(set(args.device_id)),
        "createdAt": firestore.SERVER_TIMESTAMP,
        "updatedAt": firestore.SERVER_TIMESTAMP,
    }

    print(f"Project: {PROJECT_ID}")
    print(f"Document: users/{args.uid}")
    print(f"Role: {args.role}")
    print(f"Allowed devices: {', '.join(profile['allowedDeviceIds']) or '(none)'}")
    if not args.confirm:
        print("\nPreview only. Add --confirm to write this profile.")
        return 0

    try:
        if not firebase_admin._apps:
            firebase_admin.initialize_app(options={"projectId": PROJECT_ID})
        db = firestore.client()
        ref = db.collection("users").document(args.uid)
        existing = ref.get()
        if existing.exists:
            ref.set(
                {
                    "email": profile["email"],
                    "name": profile["name"],
                    "role": profile["role"],
                    "active": True,
                    "allowedDeviceIds": profile["allowedDeviceIds"],
                    "updatedAt": firestore.SERVER_TIMESTAMP,
                },
                merge=True,
            )
            print("Updated existing profile (createdAt and unrelated fields preserved).")
        else:
            ref.set(profile)
            print("Created new profile.")
        return 0
    except Exception as exc:  # Firebase SDK errors should be visible to the operator.
        print(f"Firebase provisioning failed: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
