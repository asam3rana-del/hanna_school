# Google Play par Hanna School

## Build
GitHub Actions > **Build** > artifact **android-aab** (`app-release.aab`). Yeh Play wali build hai:
- `REQUEST_INSTALL_PACKAGES` aur `READ_CONTACTS` permission **nahi** (Play policy).
- App ke andar APK update band — update Play Store se aata hai. Contacts se phone chunne ka button chhupa.
- **android-apk** wali file (WhatsApp / seedha install) mein yeh dono features maujood hain.

## Play Console — pehli dafa
1. Create app: name **Hanna School**, default language English (ya Urdu), App, Free/Paid (app khud free —
   license key se chalti hai, is liye "Free" chunein).
2. App ID: `com.hannasolutions.school` (AAB mein pehle se).
3. **App signing:** "Use Google-generated key" + upload key = `hanna_school_upload.jks` (jo aap ke paas hai).
4. **Privacy policy URL:** https://github.com/asam3rana-del/hanna_school/blob/main/docs/PRIVACY_POLICY.md
   (repo private karna ho to yeh page kahin public rakhein — warna Google reject karta hai.)
5. **App access:** "All or some functionality is restricted" → reviewer ke liye: "Create a school and owner
   account on first launch (any name/password). Free demo (up to 30 students), no license needed for review."
6. **Ads:** No ads.
7. **Content rating:** Utility / productivity, koi violence wagera nahi.
8. **Target audience:** **18+** (app school staff ke liye hai, bachchon ke liye nahi). "Appeals to children?" → No.
9. **News app:** No. **Government app:** No. **Financial features:** No (fee record hai, payment processing nahi).

## Data safety form
| Sawal | Jawab |
|---|---|
| Data collected or shared? | **No** — data developer ko nahi jata; school ka apna device / apna Firebase |
| (agar Google zid kare) Personal info: name, phone | Stored on device, optional sync to school's own cloud, encrypted in transit (HTTPS) |
| Photos | Optional, on device / school's cloud |
| Data deletion | User can delete in app / uninstall |
| Encrypted in transit | Yes (Firebase HTTPS) |

## Store listing (English)
**Short description (80):** School fee, attendance, results & staff salary — works offline, English/Urdu.

**Full description:**
Hanna School runs your whole school from one phone or PC — even without internet.
• Monthly fee challans for all classes in one tap (3 copies: parent / school / bank), late fine, concessions, sibling discount, transport fee
• Fee collection with receipts (print, PDF, WhatsApp), partial payments, advance, refunds
• Defaulters list with months due and one-tap WhatsApp reminders
• Daily attendance, absent alerts to parents, monthly register
• Exams: marks entry, grades, positions, result cards
• Staff: attendance, salary sheet, advance, salary slips
• Timetable, homework diary, notices to parents
• Leaving & character certificates, student ID cards, parent progress report
• Admission enquiries with follow-ups
• Reports: collection, class-wise dues, expenses, profit
• Owner / manager / teacher logins, audit log, daily backup, optional multi-device sync
Made in Pakistan by Hanna Solutions — 0300-6296815

## Screenshots
Phone screenshots (kam az kam 2, behtar 6): Dashboard, Students, Fee receipt, Challan PDF, Attendance, Result.
Demo data ke liye: Settings mein school ka naam "Demo School", 10–15 students import (template se).
