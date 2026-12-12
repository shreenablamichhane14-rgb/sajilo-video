# Renewal on the phone itself: the 20-minute set-up

How to make an iPhone renew a sideloaded app by itself, with a free Apple ID, no paid account and no
computer nearby afterwards. Written on 2026-12-12 after the first set-up (iPhone on iOS 26.6, Windows 11
PC), which took a morning because the route was found on the way. With this page it is about twenty
minutes: five on the PC, ten with the phone's owner, five for the proof.

## Status
| Part | State on 2026-12-12 |
|---|---|
| Steps 1 to 6: SideStore signs, installs and renews on the phone, cable out | Proven (see "The proof") |
| Step 7: the daily automation with the phone locked | Set-up given to the owner, not yet seen working |
| Step 8: WireGuard switches itself on | Not set yet |
| A renewal on a later day with nobody touching the phone | Not yet seen |

## Say this to the owner first
- The app will still say "expires in 7 days". A free signature never lasts longer. What changes is who
  renews it: until now only a PC over the cable, from now on the phone itself, every day.
- Their part: install one free app from the App Store, allow a VPN once, type the Apple ID password once
  on the phone and one six-digit code (a second code on the PC), and about fifteen taps.
- What can go wrong is listed under "Traps". Each one has a way round it.

## The parts and why each is there
| Part | Why |
|---|---|
| SideStore (free, open source), the nightly build `0.7.0-20261027.1507+cd260851` | Signs and installs apps on the phone with the Apple ID |
| WireGuard (the official app, free, App Store; icon: a white dragon on dark red) with SideStore's built-in proxy | A loopback tunnel: through it SideStore reaches the phone's own install service. SideStore's usual helper app left the App Store on 2026-12-10 |
| A remote pairing file | Lets SideStore talk to the phone as a trusted computer would. Made once on a PC: `tools/phone_pairing.py` |
| iloader 2.4.3 (SideStore's own installer for the PC) | Puts SideStore on the phone with the App Group it needs, and makes the signing certificate |
| A Shortcuts automation | Runs SideStore's "Refresh All Apps" every day |

**The rule that shapes everything: one free Apple ID holds exactly one development certificate** (Apple
error 7460 otherwise). Use ONE signing program on the PC for that Apple ID: iloader. It packs its
certificate into SideStore, so the phone signs with the same one and nothing is revoked. Do not sign for
the same Apple ID with another tool (Sideloadly, AltServer) afterwards: it would have to revoke that
certificate.

## Step 0: on the PC, before the owner touches anything (5 minutes)
1. Phone on the cable, unlocked, Developer Mode on. `python tools/expiry.py` must answer.
2. Check every server the route needs. A dead one costs the owner a two-minute wait and a failed sign-in:
   ```
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://ani.sidestore.io/v3/client_info
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://mac-ani.jkcoxson.com/v3/client_info
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://zzz.haus/oda.json
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://servers.sidestore.io/servers.json
   ```
   The third one serves SideStore's On-Device Anisette. If it does not answer, plan to switch that
   setting off (step 4).
3. `python tools/phone_pairing.py --out <a folder outside the repo>` makes the pairing file, with no
   question on the phone. `--check-network` tries it over the phone's network port.
4. Start iloader, sign in with the Apple ID (a code goes to the owner's trusted devices: tell them
   before pressing Login), choose the phone, install SideStore (nightly). If it says "Maximum
   certificates reached", another tool made a certificate earlier: "Replace it", then every app that
   tool signed must be signed again (iloader's "Import IPA", or step 5 on the phone).
5. Put the files where the phone's file picker will show them, in SideStore's own folder:
   ```
   python ~/.claude/tools/iphone/phone.py push com.SideStore.SideStore <pairing file> /Documents/PairingFile_RemoteRP.plist
   python ~/.claude/tools/iphone/phone.py push com.SideStore.SideStore SideStore.conf /Documents/SideStore.conf
   python ~/.claude/tools/iphone/phone.py push com.SideStore.SideStore SajiloVideo.ipa /Documents/SajiloVideo.ipa
   python ~/.claude/tools/iphone/phone.py push com.SideStore.SideStore sidestore-client.json /Documents/sidestore-client.json
   ```
   `SideStore.conf` is inside SideStore's IPA (Address `10.7.0.10/24`, AllowedIPs `10.7.0.1/32`,
   Endpoint `127.0.0.1:51820`). `sidestore-client.json` holds `clientInfo` and `userAgent` from the
   live answer of `https://mac-ani.jkcoxson.com/v3/client_info` (a "Mac OS X" label; SideStore issues
   1745 and 1790 say Apple refuses the label this build sends by itself).
6. Start following SideStore's log, so nobody has to be asked how a step went:
   `python ~/.claude/tools/iphone/phone.py logs com.SideStore.SideStore --until "<what the next step logs>" --since-now`

## Steps 1 to 6: on the phone, with the owner (10 minutes)
Give the steps one block at a time, as the last thing in the message, and read the log instead of asking.

1. **WireGuard.** App Store > WireGuard (WireGuard Development Team) > install. Open it > "Add a
   tunnel" > "Create from file or archive" > On My iPhone > SideStore > `SideStore.conf` > Allow (the
   phone asks for its passcode) > switch the tunnel on.
2. **SideStore, first run.** Open SideStore ("Untrusted Developer"? Settings > General > VPN & Device
   Management > the Apple ID > Trust). Get Started > Select Pairing File > On My iPhone > SideStore >
   `PairingFile_RemoteRP.plist`. One more alert titled "Pairing File" can follow: Cancel (it is left
   over from the start; "Invalid Pairing File" would be a real problem). The next pages have "Set Up
   Later": use it for the sign-in page.
3. **The proxy.** SideStore > Settings tab > scroll to the very LAST block, ADVANCED SETTINGS > User
   Customizations > switch "EMProxy (WireGuard) Server" on > Restart Now. Open SideStore again.
   The log must show `probeVPNHandshake succeeded!` and `tunnel_create_rppairing succeeded`.
4. **The sign-in.** Same page (User Customizations) > Anisette Client Configuration > ACTIONS >
   Import Config JSON > `sidestore-client.json`. If the On-Device Anisette server was dead in step 0:
   switch "On-Device Anisette" off on that page (the app restarts). Then Settings tab > the top row
   "Sign in with Apple ID" > Apple ID, password, the six-digit code. The log must show
   `Using running bundle certificate` and `authentication succeeded`. A "Revoke Certificates" question
   means the certificate inside SideStore is not the account's: stop and think (see the rule above).
5. **The app.** My Apps tab > + (top left) > On My iPhone > SideStore > `SajiloVideo.ipa`. Four
   seconds. It goes over the installed app (same bundle id), so her videos stay.
6. **The proof.** Pull the cable out. My Apps > Refresh All. Plug the cable in.
   `python tools/expiry.py` must show a signing time from while the cable was out.

## Steps 7 and 8: so that nobody has to press anything
7. **The daily automation.** Shortcuts > Automation > + > Time of Day > pick a time, Daily > Run
   Immediately (not "Run After Confirmation"), "Notify When Run" off > Next > New Blank Automation >
   search "Refresh" > "Refresh All Apps" (SideStore's icon) > Done. The action renews every app each
   time, SideStore last; it works 27 seconds in the background and then asks to go on in the app. A
   renewal takes about 4 seconds when the tunnel is up.
   Test it: set the time five minutes ahead, lock the phone, pull the cable, wait, plug in, then
   `python ~/.claude/tools/iphone/phone.py profiles --after <UTC time before the cable came out>`.
8. **WireGuard on by itself.** WireGuard > the tunnel > Edit > On-Demand Activation: Cellular on,
   Wi-Fi on > Save. The tunnel only carries the address 10.7.0.1, so nothing else on the phone goes
   through it. Only one VPN can be on at a time on an iPhone: another VPN app would switch it off.

## The proof (2026-12-12)
- 11:31 sign-in on the phone accepted, certificate taken from the bundle, no revoke question.
- 11:33 SideStore installed the app in place: found the existing App ID, new profile, signed,
  installed in 4 seconds.
- 11:36:12 cable out. 11:36:22 "Refresh All": the app renewed at 11:36:25, SideStore at 11:36:26.
  11:36:42 cable in. `tools/expiry.py`: signed 11:36, ends seven days later.

## Traps (each one cost real time once)
| What you see | Why | What to do |
|---|---|---|
| SideStore opens and says its database cannot start | It was installed by a tool that signs without the App Group (Sideloadly does) | Install it with iloader |
| "You already have a current iOS Development certificate" (7460), or "Maximum certificates reached" | One certificate per free Apple ID | One signing program per Apple ID; replace, then sign everything again |
| A second "Pairing File" alert right after the import | Left over from the app's start | Cancel |
| "ADVANCED SETTINGS" cannot be found | It is the last block of SideStore's own Settings tab, below CREDITS and BETA TESTING | Scroll to the end |
| Sign-in spins for two minutes, then "Failed to Sign In ... -1001" | The On-Device Anisette server did not answer; nothing reached Apple, the password is fine | Switch On-Device Anisette off, sign in again |
| Renewals fail on the helper server later | SideStore walks a list of 22 servers from the first one and remembers the one that answered | ADVANCED SETTINGS > Anisette Servers > tap `jkcoxson` |
| A block DIAGNOSTICS > Developer Options at the end of Settings ("Delete Database", "Clear Keychain Items") | This nightly switches it on at every start | Never tap anything there. It cannot be hidden |
| A refresh fails in the first seconds after SideStore restarted | WireGuard still talks in the old session; SideStore's check waits 10 seconds, WireGuard renews its session after about 15 | Wait a minute, refresh again |
| The laptop "pressed" a button and nothing happened; a setting written into the app's preferences file came back | Remote presses do not reach a sideloaded app; the phone keeps its own copy of an app's preferences | The owner taps; files go in through the app's own import |

## What renewal depends on from now on
1. WireGuard's tunnel is on (step 8 keeps it on).
2. A helper ("anisette") server answers. SideStore's own was down for part of the set-up morning.
3. Apple accepts the stored sign-in without asking for a new code.
4. The automation fires and the phone has internet at that time.
5. SideStore and WireGuard stay on the phone. Removing either stops the renewals.

Seven days must pass with every daily try failing before the app stops opening.

## If it has stopped
- Still within the 7 days: open WireGuard and switch the tunnel on, open SideStore > My Apps >
  Refresh All.
- Both SideStore and the app have run out: a PC is needed once. iloader > sign in > install SideStore
  again, then install the app's IPA through SideStore (or iloader's "Import IPA"). The videos are still
  there as long as the app's icon was never deleted: an expired app keeps its data, and installing over
  it brings everything back.

## Sources
- SideStore: https://github.com/SideStore/SideStore (releases, issues 1237, 1745, 1790, 1816)
- iloader: https://github.com/nab138/iloader
- minimuxer: https://github.com/SideStore/minimuxer
- The helper server list: https://servers.sidestore.io/servers.json
- WireGuard for iOS: https://apps.apple.com/app/wireguard/id1441195209
