# Renewal on the phone itself: the 20-minute set-up

How to make an iPhone renew a sideloaded app by itself, with a free Apple ID, no paid account and no
computer nearby afterwards. Written on 2026-12-12 after the first set-up (iPhone on iOS 26.6, Windows 11
PC), which took a morning because the route was found on the way. With this page it is about twenty
minutes: five on the PC, ten with the phone's owner, five for the proof.

## Status
| Part | State |
|---|---|
| Steps 1 to 6: SideStore signs, installs and renews on the phone, cable out | Proven 2026-12-12 (see "The proof") |
| Step 7: the automation renews with the phone locked and the cable out | Proven 2026-12-12 (see "The proof") |
| Step 8: WireGuard switches itself on | Set: WireGuard's first page shows "On-Demand" under the tunnel |
| A renewal on a later day with nobody pressing anything | Seen 2026-12-13: the charger automation renewed both apps at 15:43 (SideStore's log, 4.6 s). One try earlier that day failed with "The network connection was lost", as allowed for |
| Step 9: no card "All apps have been refreshed." after each renewal | Done 2026-12-13 (see "Step 9") |
| What happens to the old signing profiles (one is left behind per app at every renewal) | Not known: see "Old profiles" |

## Say this to the owner first
- The app will still say "expires in 7 days". A free signature never lasts longer. What changes is who
  renews it: until now only a PC over the cable, from now on the phone itself, every time it goes on or
  off the charger.
- Their part: install one free app from the App Store (two if Apple's Shortcuts app was removed from the
  phone), allow a VPN once, type the Apple ID password once on the phone and one six-digit code (a second
  code on the PC), and about twenty taps.
- What can go wrong is listed under "Traps". Each one has a way round it.

## The parts and why each is there
| Part | Why |
|---|---|
| SideStore (free, open source), the nightly build `0.7.0-20261027.1507+cd260851` | Signs and installs apps on the phone with the Apple ID |
| WireGuard (the official app, free, App Store; icon: a white dragon on dark red) with SideStore's built-in proxy | A loopback tunnel: through it SideStore reaches the phone's own install service. SideStore's usual helper app left the App Store on 2026-12-10 |
| A remote pairing file | Lets SideStore talk to the phone as a trusted computer would. Made once on a PC: `tools/phone_pairing.py` |
| iloader 2.4.3 (SideStore's own installer for the PC) | Puts SideStore on the phone with the App Group it needs, and makes the signing certificate |
| Apple's Shortcuts app with one automation | Runs SideStore's "Refresh All Apps" every time the phone goes on or off the charger. The app can be missing: it is one of Apple's apps that an owner can remove |

**The rule that shapes everything: one free Apple ID holds exactly one development certificate** (Apple
error 7460 otherwise). Use ONE signing program on the PC for that Apple ID: iloader. It packs its
certificate into SideStore, so the phone signs with the same one and nothing is revoked. Do not sign for
the same Apple ID with another tool (Sideloadly, AltServer) afterwards: it would have to revoke that
certificate.

## Step 0: on the PC, before the owner touches anything (5 minutes)
1. Phone on the cable, unlocked, Developer Mode on. `python tools/expiry.py` must answer.
2. Check that every app the owner will be asked to open is on the phone, Apple's own included:
   `python ~/.claude/tools/iphone/phone.py has com.apple.shortcuts`. The first set-up lost 50 minutes to
   steps written for a Shortcuts app that had been removed from the phone.
3. Check every server the route needs. A dead one costs the owner a two-minute wait and a failed sign-in:
   ```
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://ani.sidestore.io/v3/client_info
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://mac-ani.jkcoxson.com/v3/client_info
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://zzz.haus/oda.json
   curl -s -m 15 -o /dev/null -w "%{http_code} %{time_total}s\n" https://servers.sidestore.io/servers.json
   ```
   The first one is the server the phone will ask at every renewal (see "The helper server"). The third
   one serves SideStore's On-Device Anisette. If it does not answer, plan to switch that setting off
   (step 4).
4. `python tools/phone_pairing.py --out <a folder outside the repo>` makes the pairing file, with no
   question on the phone. `--check-network` tries it over the phone's network port.
5. Start iloader, sign in with the Apple ID (a code goes to the owner's trusted devices: tell them
   before pressing Login), choose the phone, install SideStore (nightly). If it says "Maximum
   certificates reached", another tool made a certificate earlier: "Replace it", then every app that
   tool signed must be signed again (iloader's "Import IPA", or step 5 on the phone).
6. Put the files where the phone's file picker will show them, in SideStore's own folder:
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
7. Start following SideStore's log, so nobody has to be asked how a step went:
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
7. **The automation.** If the Shortcuts app is not on the phone (step 0): App Store > Shortcuts (by
   Apple) > the cloud or Get. Then Shortcuts > Automation (bottom) > New Automation (or the + at the top
   right) > Charger > tick both "Is Connected" and "Is Disconnected" > Run Immediately (not "Run After
   Confirmation") > Next > New Blank Automation > search "Refresh" > "Refresh All Apps" (SideStore's
   icon) > Done. From then on every plug and unplug of the charger renews every app, SideStore last.
   Test it at once, pulling the cable is the trigger:
   - on the PC, `python ~/.claude/tools/iphone/phone.py lock-events` (it prints the time the phone
     locks and ends when the cable goes) and note the UTC time;
   - the owner presses the side button, pulls the cable, counts to 20 and plugs it in again;
   - `python ~/.claude/tools/iphone/phone.py profiles --after <that UTC time>` shows the new profiles,
     and SideStore's log shows `BackgroundRefreshAppsOperation` with `Execution SUCCESS` for each app.
   A second automation with "Time of Day" can be added the same way. It was not tried here.
8. **WireGuard on by itself.** WireGuard > the tunnel > Edit > On-Demand Activation: Cellular on,
   Wi-Fi on > Save. WireGuard's first page then shows "On-Demand" under the tunnel's name. The tunnel
   only carries the address 10.7.0.1, so nothing else on the phone goes through it. Only one VPN can be
   on at a time on an iPhone: another VPN app would switch it off.

## Step 9: no card after each renewal (needs the PC once)
After every renewal Shortcuts put a card at the top of the screen, "All apps have been refreshed.", with a
big Done button, and it stayed there until someone tapped Done. It is not a notification (Notification
Center holds none, and the automation's "Notify When Run" was already off). It is the action's own answer,
which Shortcuts shows because the action's "Show When Run" is on by default, and iOS 26.6's editor shows
no switch for it. The way that worked on 2026-12-13, phone on the cable, developer tunnel open:
1. Shortcuts > Automation > the charger automation > the "Refresh All Apps" row > Action Options (the
   small icon at the left of the block) > Copy.
2. On the PC: `python ~/.claude/tools/iphone/clipboard.py param ShowWhenRun=false`.
3. Action Options > Paste Below. The first time iOS asks "'Shortcuts' would like to paste from
   'dtpasteboardd'": Allow Paste.
4. Remove the upper (old) block with the remove button at its right end, then Back, then Done.
5. Check: open the automation again, Action Options > Copy, and `clipboard.py show` must print
   `"ShowWhenRun": false`. Leave with Back and Cancel. Then `clipboard.py clear`.

The taps can be the owner's or the PC's (`~/.claude/tools/iphone/hands.py`, through the app's UI-test
runner). The proof, 2026-12-13: a second automation "When Calculator is opened" with the changed action
ran at 17:27:42 when Calculator started. Both apps renewed in 7.2 s (SideStore's log), a picture of the
screen 14 s later showed no card (before the change the card had stayed until Done was tapped), and the
system log showed no "UI presenter" being started. That test automation was deleted afterwards. A failed
renewal still shows SideStore's own notification "Failed to Refresh Apps": that one is wanted.

## The proof (2026-12-12, times on the PC's clock)
- 11:31 sign-in on the phone accepted, certificate taken from the bundle, no revoke question.
- 11:33 SideStore installed the app in place: found the existing App ID, new profile, signed,
  installed in 4 seconds.
- 11:36:12 cable out. 11:36:22 "Refresh All": the app renewed at 11:36:25, SideStore at 11:36:26.
  11:36:42 cable in. `tools/expiry.py`: signed 11:36, ends seven days later.
- 12:46:37 cable pulled: the automation started "Refresh All Apps" in the background and both apps were
  renewed at 12:46:49 (12.6 seconds), cable out. 12:47:01 cable in: it ran again (13.7 seconds).
- 12:56:39 the phone locked (recorded from the PC). 12:56:42 cable pulled: both apps renewed by
  12:56:48 (5.7 seconds) with the phone locked and the cable out; the new profiles carry the time
  12:56:47. 12:57:02 cable in: SideStore started from nothing and renewed both again (15.3 seconds).

## The helper server: what a renewal needs from it
Read in the source of this build (SideSign `752d1ef`, AnisetteKit `db8b410`) and measured on 2026-12-12.
- Every renewal asks a helper ("anisette") server once and reuses the answer for 30 seconds.
- It asks the server it used last, `ani.sidestore.io` after a first sign-in. The request gives up after
  15 seconds, then tries an old-style request on the same server for up to 15 more, and only then moves
  down its list of 22.
- The phone keeps its own sign-in identity (a small blob made at the first sign-in, through that server)
  and sends it along. A server that cannot use it answers "not provisioned" and SideStore moves on. It
  does not make a new identity by itself. Whether any other server on the list can use the blob was not
  tested (that would mean sending the blob to servers run by strangers), so do not count on the list
  when the first server is down.
- That day, asked from the PC, the first five names on the list and `ani.npeg.us` answered with the same
  timings, as one machine would: nothing within 15 seconds around 12:20, 11 to 17 seconds until 12:36,
  8.5 seconds at 13:06. Asked by the phone, the same server took 21 seconds at the sign-in and 0.6 to
  2 seconds at each of the four renewals. `mac-ani.jkcoxson.com` and `ani.jkcoxson.com` run the same
  server program and answered the PC in one to two seconds all day. Most of the others run a different
  server program.
- A background run has 27 seconds in all (next section), so when the first server is silent the run ends
  before a second server is asked.
- So a renewal fails at a moment when that one machine is slow, and works at the next try. Changing
  the server by hand (SideStore > Settings > Anisette Servers) was NOT tried. If the new server cannot
  use the blob, a new identity is needed, and that means signing in again with a six-digit code, with
  the owner present.

## How long a renewal takes
The Shortcuts action may work 27 seconds in the background. Then it asks to go on in the app, which
nobody answers on a locked phone. Measured on 2026-12-12:

| Case | Time |
|---|---|
| SideStore still in memory, everything fast | 5.7 s |
| The same, Apple's servers slower | 12.6 s and 13.7 s |
| SideStore started from nothing 15 seconds after its last run | 15.3 s, of which 9.8 s waiting for WireGuard to renew its session |

A helper answer slower than about ten seconds on top of a start from nothing passes the 27 seconds. What
becomes of such a run on a locked phone was not seen: count it as lost. The next plug or unplug tries
again.

## Old profiles
SideStore's refresh installs a new signing profile for each app and removes nothing (its source:
`RefreshAppOperation` only installs; removal exists only for deactivating an app). After the first day 29
profiles were on the phone: 19 for the app, 8 for SideStore, 2 of a test app that had already been removed.
Each is valid for 7 days. Whether iOS clears expired ones by itself was not seen yet: the first one ends on
2026-12-18 at 14:46 UTC. `python ~/.claude/tools/iphone/phone.py profiles` lists them, oldest first.

If they turn out to stay: a charger automation that fires four times a day leaves about 3,000 a year. Then
either make the automation fire once a day (Time of Day instead of Charger), or remove expired ones from a
PC now and then (`python -m pymobiledevice3 provision remove <uuid>`; never the newest one of an app).

## Traps (each one cost real time once)
| What you see | Why | What to do |
|---|---|---|
| The owner cannot find the app a step names | It is not on the phone. Apple's own apps (Shortcuts) can be removed | Check with `phone.py has <bundle id>` before giving the step |
| SideStore opens and says its database cannot start | It was installed by a tool that signs without the App Group (Sideloadly does) | Install it with iloader |
| "You already have a current iOS Development certificate" (7460), or "Maximum certificates reached" | One certificate per free Apple ID | One signing program per Apple ID; replace, then sign everything again |
| A second "Pairing File" alert right after the import | Left over from the app's start | Cancel |
| "ADVANCED SETTINGS" cannot be found | It is the last block of SideStore's own Settings tab, below CREDITS and BETA TESTING | Scroll to the end |
| Sign-in spins for two minutes, then "Failed to Sign In ... -1001" | The On-Device Anisette server did not answer; nothing reached Apple, the password is fine | Switch On-Device Anisette off, sign in again |
| A renewal fails on a day when the helper server is slow or down | The request gives up after 15 seconds, and the stored identity may only work on the server that made it (see "The helper server") | Nothing: the next plug or unplug tries again. Do not switch the server without the owner present |
| A block DIAGNOSTICS > Developer Options at the end of Settings ("Delete Database", "Clear Keychain Items") | This nightly switches it on at every start | Never tap anything there. It cannot be hidden |
| A refresh fails when SideStore started from nothing less than three minutes after its last run | WireGuard still talks in the session of the old process and renews it after about 10 to 15 seconds; SideStore's check gives up at 10 (on 2026-12-12 it passed once with a quarter of a second to spare and failed once) | Nothing: the next try works. In daily use two triggers are hours apart |
| The PC's watcher says "cable out" although nobody pulled it, or misses a short pull | One empty answer from the PC's USB service while other commands used the phone; slow readings | `phone.py wait-cable` counts two clean readings in a row and reads every second or two |
| The laptop "pressed" a button and nothing happened; a setting written into the app's preferences file came back | Remote presses do not reach a sideloaded app; the phone keeps its own copy of an app's preferences | The owner taps, or `hands.py` through the UI-test runner; files go in through the app's own import |
| A test automation "When <app> is opened" does not fire | An App trigger fires only when the app starts, not when a running copy comes to the front | Go Home, end the app, open it again |
| "'Shortcuts' would like to paste from 'dtpasteboardd'", and the PC's UI test stops answering | The PC wrote the clipboard; the alert belongs to another process and blocks the test | Allow Paste (the test can tap it when pointed at the Home screen's process) |

## What renewal depends on from now on
1. WireGuard's tunnel is on (step 8 keeps it on).
2. SideStore's helper server answers within 15 seconds at that moment (see "The helper server").
3. Apple accepts the stored sign-in without asking for a new code.
4. The automation fires and the phone has internet at that moment.
5. SideStore, WireGuard and Shortcuts stay on the phone. Removing any of them stops the renewals.

Seven days must pass with every try failing before the app stops opening.

## If it has stopped
- Still within the 7 days: open WireGuard and switch the tunnel on, open SideStore > My Apps >
  Refresh All.
- Both SideStore and the app have run out: a PC is needed once. iloader > sign in > install SideStore
  again, then install the app's IPA through SideStore (or iloader's "Import IPA"). The videos are still
  there as long as the app's icon was never deleted: an expired app keeps its data, and installing over
  it brings everything back.

## Sources
- SideStore: https://github.com/SideStore/SideStore (releases, issues 1237, 1745, 1790, 1816)
- SideSign, the signing library inside it: https://github.com/SideStore/SideSign
- AnisetteKit, its helper-server client: https://github.com/mahee96/AnisetteKit
- iloader: https://github.com/nab138/iloader
- minimuxer: https://github.com/SideStore/minimuxer
- The helper server list: https://servers.sidestore.io/servers.json
- WireGuard for iOS: https://apps.apple.com/app/wireguard/id1441195209
