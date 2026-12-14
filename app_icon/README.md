# Hanna School — app icon

Hanna Software Series ka style: navy blue background `#0E2A55`, patli gold ring, gold **H** ke do pillar,
beech mein (H ki crossbar) khuli **kitab** aur upar **graduation cap**.

- `hanna_school_icon.svg` — poora icon (master). `hanna_school_foreground.svg` — bina background (Android adaptive).
- `android/` — CI `android/app/src/main/res/` mein copy karta hai (background `#0E2A55`).
- `ios/icon_<px>.png` — CI AppIcon.appiconset ki har PNG isi size se badalta hai (alpha nahi).
- Windows: `../windows_assets/app_icon.ico`. App ke andar logo: `../assets/images/logo.png`.

Icon badalna ho to SVG badal kar PNG/ICO dobara banayein (rsvg-convert + Pillow).
