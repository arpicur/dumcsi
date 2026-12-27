# Dumcsi

Egyszerű Mac-app, amely a Facebook üzeneteit külön ablakban nyitja meg, böngésző nélkül.

> **Nem hivatalos app.** A Dumcsi magánprojekt a Facebook Messenger használatához. Nem a Meta készítette, nem áll vele kapcsolatban, és a Meta nem hagyta jóvá. A Facebook és a Messenger a Meta védjegye.

## Letöltés

**[Dumcsi.zip letöltése](https://github.com/arpicur/dumcsi/releases/latest/download/Dumcsi.zip)**

macOS 13 vagy újabb kell hozzá. Apple chipes és Inteles Macre is készült.

## Telepítés

1. Csomagold ki a zipet, és húzd a **Dumcsi** appot az **Alkalmazások** mappába.
2. Indítsd el onnan. A Mac először letiltja, mert az app nincs Apple-tanúsítvánnyal aláírva.
3. Nyisd meg a **Rendszerbeállítások → Adatvédelem és biztonság** oldalt, és lent kattints a **Megnyitás mindenképp** gombra. ([Az Apple leírása](https://support.apple.com/en-au/102445))
4. Lépj be a saját Facebook-fiókoddal.

## Mit tud?

- Csak a csevegést mutatja, a Facebook többi része nélkül. A többi link a böngésződben nyílik meg.
- Mac-értesítést küld az új üzenetekről, és a Dockban mutatja az olvasatlanok számát.
- Fájlokat küldhetsz és tölthetsz le vele. Hívásokhoz a kamera és a mikrofon használatát kéri.
- Magyarul, szlovákul és angolul tud. Alapból a Mac nyelvét követi, más nyelv esetén angol. Átállítás: **Dumcsi menü → Nyelv**.
- **Dumcsi menü → Beállítások:** ötféle ikon, az üzenetek tartalmának elrejtése az értesítésekben, indulás bejelentkezéskor, ikon a felső menüsorban az olvasatlanok számával.
- Az ablak bezárása után is fut, hogy az értesítések megérkezzenek. Kilépés: **⌘Q**.

## Frissítés

A Dumcsi induláskor és 6 óránként megnézi, van-e itt új verzió. Ha van, a **Frissítés** gombbal telepítheted. Kézzel is kereshetsz: **Dumcsi menü → Frissítés keresése…**

Az app csak olyan frissítést telepít, amelynek érvényes a digitális aláírása. Frissítés után a Mac újra kérheti a kamera, a mikrofon vagy az értesítések engedélyezését.

## Adataid

A belépés a Facebook saját oldalán történik, és a Mac-eden marad meg. A Dumcsinak nincs saját szervere. A frissítések kereséséhez a GitHubhoz, a csevegéshez a Facebookhoz kapcsolódik.

## Fejlesztőknek

Fordítás: `./build.sh`. Új kiadás: `version.conf` és a `release_notes` mappa módosítása, commit és push, majd `./release.sh`. A kiadáshoz szükséges titkos aláírókulcs nincs a tárhelyben.

---

*Dumcsi is an unofficial macOS wrapper for Facebook messages. It is not made by, affiliated with or endorsed by Meta.*
