# Hanna School — School Fee Management

**Hanna Solutions** ka school fees software (Android + Windows PC). Hanna series ka design (grey + gold),
English / اردو, offline-first, aur **online sync (mobile + PC, kai devices)**. Base: Hanna Fitness ka dhancha
(login, roles, license, backup, sync, update, PDF) — gym ke hisse hata kar school ke hisse lagaye gaye.

## Kya kya hai
- **Dashboard** — kul students, aaj ki fee, kul baqaya, is mahine ka bill vs wasooli %, defaulters, kharche,
  "is mahine ke challan abhi nahi bane" yaad-dahani, taaza raseedein.
- **Classes & fees** — Playgroup se Class 10 pehle se bani (fee khud bharein), section (A / B), monthly fee,
  admission fee, tarteeb. **Promote**: naye session par poori class agli class mein ya "Passed out".
- **Students** — admission no (ADM-0001), roll no, walid ka naam, phone (contacts se), B-form, photo, class,
  **monthly concession**, **transport fee**, **family code** (bhai behan jorna; walid ke phone se khud bane).
  Search + class filter + Active / Baqaya / Left / Passed out. "Left" karne par naye challan band, hisaab rehta hai.
- **Naya daakhla** — admission fee, purana baqaya (pichle register se) aur usi waqt wasooli + raseed.
- **Monthly challans** — mahina chunein, classes chunein, issue / due date, is mahine ki ezafi fee (Exam fee
  waghera) => har active student ka challan (tuition − concession − sibling discount + transport + ezafi).
  Pehle se bana ho to dobara nahi banta. **Print all**: har challan A4 par 3 copy (Parent / School / Bank),
  pichla baqaya aur due date ke baad wali raqam ke saath.
- **Ezafi fee** — poori class ya ek student par (Exam, Annual, Books, Uniform...). **Late fine** — due date
  guzarne par baqaya walon par ek dafa.
- **Fee wasooli** — student dhoondein, baqi mahinon ki list, poori / adhoori payment, Cash / JazzCash /
  Easypaisa / Bank / Card, raseed (80mm print / PDF / WhatsApp) jis par "kis mahine ki" likha hota hai.
  Zyada di to **advance**. Refund (manager), ghalat entry delete (owner / manager sirf aaj ki).
- **Student ka khaata** — har challan aur payment, chalta baqaya.
- **Defaulters** — class-wise, 2+ / 3+ mahine wale, kaun se mahine baqi; ek tap par WhatsApp reminder
  (Settings se message badlein), call, fee wasool; poori list A4 PDF print / share.
- **Reports** — aaj / mahina / pichla mahina / saal / apni tareekhein: wasooli, bill, refund, kharche, khalis;
  tareeqa-wise, class-wise, kharche ki tafseel; 6 mahine ka bill vs wasooli chart; class-wise baqaya.
- **Expenses** — teacher salaries, rent, bijli, stationery...
- **Staff logins** — Owner / Manager / Reception (clerk) roles, fingerprint login + app lock. Clerk: daakhla
  aur fee; concession / transport, challan banana, refund, delete, kharche, reports nahi.
- **Audit log**, **License** (14 din trial; app code `hanna_school`), **App update**, **Backup** (roz khud-kaar,
  Export / Restore), **Online sync** (Firebase Firestore, har device par wahi School Code).

## Settings > Fee & challan
Admission no prefix · fee ki aakhri tareekh (mahine ka din) · late fine · sibling discount % · challan par bank ki
tafseel · challan note · currency · WhatsApp reminder (`{name} {father} {class} {school} {dues} {months} {date}`) ·
raseed ka footer.

## Build (GitHub Actions)
1. GitHub par **naya repo** (maslan `Hanna-School`), default branch `main`.
2. Is folder ka sab kuch (`.github` samait) push karein. Actions > **Build**: `android-apk`, `android-aab`,
   `windows-build` (exe + installer).
3. Android signing: repo Secrets mein `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD` (Hanna POS wale).
4. Pehli build ke baad artifact **`pubspec-lock`** ki `pubspec.lock` root mein commit karein.

App ID: `com.hannasolutions.school` (baqi Hanna apps ke saath alag install). App ka naam: `lib/app_info.dart`,
`tools/android_fix.sh`, `.github/workflows/build.yml`.

## Online sync (ek dafa)
Hanna Fitness wala hi tareeqa (`docs/CLOUD_SYNC_SETUP.md`): naya Firebase project, `firebase/firestore.rules`
publish, Anonymous sign-in ON, Android app `com.hannasolutions.school`, har device par same **School Code**,
Firestore `gym_members/<Device ID>` mein `gym` = School Code (field ka naam `gym` hi hai), owner par `owner: true`,
baqi par `access` = `manager` / `reception`.

## License key
App code `hanna_school`, apni alag key-pair. Keys **Hanna-School-License-Generator.html** se banti hain (offline,
private key us file ke andar — woh file sirf owner ke paas, is repo mein KABHI nahi). Customer ki Device ID
(Settings › License) + school ka naam + plan => key. Bina key muft demo (30 students); 14 din ka poora trial = generator ka "trial" plan. Device ID hardware (Android ID / Windows MachineGuid) se — reinstall ya clear data par nahi badalti.
