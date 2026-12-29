"""Check the three App Store profiles against the runner's distribution identity."""
import base64
import datetime
import hashlib
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import uuid

work, profiles = map(pathlib.Path, sys.argv[1:])
team = os.environ['DEVELOPMENT_TEAM']
identities = re.findall(r'\b([0-9A-F]{40}) "Apple Distribution:', (work / 'identities').read_text())
if len(identities) != 1:
    sys.exit('Expected one valid Apple Distribution identity with a private key.')

settings = ['CODE_SIGN_STYLE = Manual', 'CODE_SIGN_IDENTITY = Apple Distribution']
mapping = {}
for target, secret in [('ScrollSee', 'PROFILE_APP_BASE64'), ('Broadcast', 'PROFILE_BROADCAST_BASE64'),
                       ('Share', 'PROFILE_SHARE_BASE64')]:
    bundle = os.environ['APP_ID'] + ('' if target == 'ScrollSee' else '.' + target)
    src = work / (target + '.mobileprovision')
    try:
        data = base64.b64decode(''.join(os.environ[secret].split()), validate=True)
        src.write_bytes(data)
        result = subprocess.run(['security', 'cms', '-D', '-i', src], capture_output=True, check=True)
        profile = plistlib.loads(result.stdout)
        identifier = profile['UUID']
        if str(uuid.UUID(identifier)) != identifier.lower():
            sys.exit(f'Invalid UUID for {secret}.')
        # Xcode resolves the profile specifier by its display name. Keep the
        # original UUID spelling for installation and cleanup on the runner.
        name = profile['Name']
        if not re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_. -]*', name) or name in mapping.values():
            sys.exit(f'Use a distinct simple profile name for {secret}.')
        ent = profile['Entitlements']
        app = ent['application-identifier']
        if (team not in profile['TeamIdentifier'] or app.partition('.')[2] != bundle
                or os.environ['GROUP_ID'] not in ent.get('com.apple.security.application-groups', [])
                or ent.get('get-task-allow') or 'ProvisionedDevices' in profile
                or profile.get('ProvisionsAllDevices') or not ent.get('beta-reports-active')
                or profile['ExpirationDate'] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)):
            sys.exit(f'Check {secret}: App Store type, expiry, team, Bundle ID and App Group.')
        # Xcode identifies a codesigning identity by its SHA-1 certificate fingerprint.
        if not any(hashlib.sha1(cert).hexdigest().upper() == identities[0] for cert in profile['DeveloperCertificates']):
            sys.exit(f'{secret} does not match the distribution certificate.')
    except Exception:
        sys.exit(f'Could not decode {secret}. Use Base64 of the original provisioning profile.')
    dest = profiles / (identifier + '.mobileprovision')
    with dest.open('xb') as output:
        output.write(data)
    with (work / 'installed').open('a') as installed:
        print(identifier, file=installed)
    settings.append(f'SCROLLSEE_PROFILE_{target} = {name}')
    mapping[bundle] = name

(work / 'Signing.xcconfig').write_text('\n'.join(settings) + '\n')
options = dict(method='app-store-connect', destination='upload', signingStyle='manual',
               signingCertificate=identities[0], provisioningProfiles=mapping, teamID=team,
               manageAppVersionAndBuildNumber=False, uploadSymbols=True)
(work / 'ExportOptions.plist').write_bytes(plistlib.dumps(options))
