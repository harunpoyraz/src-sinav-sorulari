# SRC 1-5 & Kurye Sınav Soruları — Flutter Android ROAS Uygulaması

Güncel MEB **40 soruluk / 45 dakikalık / 60 puan (24 doğru) barajlı e-Sınav** formatına uygun, tüm belgeleri (**SRC 1, 2, 3, 4, 5 ADR ve SRC Kurye**) kapsayan offline-first Flutter Android uygulaması.

## Soru Arşivi Özeti (`assets/data/questions/`)
- **Toplam 620 benzersiz doğrulanmış soru** (**148 Tuzak Soru** rozetli, tamamı çözümlü ve detaylı açıklamalı):
  - `common_traffic.json` (45) + `traffic_signs_scenarios.json` (55) — Trafik Kuralları, Levhalar, Senaryolar
  - `tachograph_laws.json` (45) + `src_advanced_laws_cases.json` (55) — 4925 KTK, Takograf/AETR, Sigorta, İş Hukuku, Trafik Psikolojisi, Harita
  - `first_aid_vehicle.json` (45) — İlk Yardım Yönetmeliği + Araç Tekniği & Defansif Sürüş
  - `passenger_src1_src2.json` (35) — Yolcu Taşımacılığı, Bagaj, Bilet, Engelli/Çocuk Hakları, İletişim
  - `cargo_src3_src4.json` (35) — Eşya/Kargo, Gabari, İstifleme, Ağırlık, Lojistik, Soğuk Zincir
  - `international_src1_src3.json` (35) — AETR, CMR, TIR, ATA Karnesi, 5607 Kaçakçılık, Yeşil Kart, Sınır Kapıları
  - `adr_src5.json` (55) + `adr_src5_specialist.json` (55) — ADR 9 Sınıf, Turuncu Levha, Kemler, UN No, Tanker, Sınıf 1 & 7 Uzmanlık
  - `kurye_src.json` (45) + `kurye_passenger_cargo_extra.json` (55) + `meb_curriculum_complete.json` (60) — SRC Kurye, P1/P2, Motosiklet Güvenliği ve Tam MEB Müfredat Tamamlama
- **Belge Başına Soru Havuzu:** `SRC 1: 361`, `SRC 2: 334`, `SRC 3: 382`, `SRC 4: 336`, `SRC 5 (ADR): 130`, `SRC Kurye: 248`.
- **Rehber & Görsel Modüller:** 12 kapsamlı hap özet (`assets/data/summaries.json`), vektörel ADR Turuncu Levha & 9 Sınıf & Trafik Levhaları galerisi, 560 soruda anlık arama.
- **Kullanıcı Deneyimi:** Koyu Mod (Gece Modu), Yazı Boyutu (`A-/A+`), Günlük Çalışma Serisi (Streak), 10 soruluk Hızlı Test, 40 soruluk e-Sınav simülasyonu, Yanlışlarım tekrar destesi ve Geçmiş Denemeler.

## Canlıya Çıkış (ROAS SDK Bağlantısı)
`lib/services/roas_services.dart` dosyasında 3 servis hazır arayüzle ayrılmıştır:
1. **Firebase Analytics (GA4 → Google Ads tROAS):** `firebase_core` + `firebase_analytics` ekleyip `RoasAnalyticsService._dispatchToFirebase` içindeki tek satırı açın (`onboarding_complete`, `exam_started`, `exam_completed`, `paywall_viewed`, `in_app_purchase`, `ad_impression`).
2. **Hibrit Reklam Mediation (AppLovin MAX + AdMob):** `applovin_max` (veya `google_mobile_ads`) ekleyip `AdMonetizationService` içine Ad Unit ID'lerinizi bağlayın.
3. **RevenueCat + Google Play Billing:** `purchases_flutter` ekleyip `SubscriptionService.purchase` içine Google Play ürün ID'lerinizi (`src_weekly_pro`, `src_pass_pack_179`, `src_pass_pack_149`, `src_all_lifetime_249`) bağlayın.

## Çalıştırma & Test
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
