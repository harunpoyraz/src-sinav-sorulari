# Firebase & Google Play Uygulama İçi Satın Alma (IAP) Kurulum Kılavuzu

Kod tarafındaki tüm entegrasyon (`firebase_core`, `firebase_analytics`, `firebase_crashlytics`, `in_app_purchase`, `completePurchase` onayı, `restorePurchases` ve Google Ads tROAS `logPurchase` / `ad_impression` olayları) tamamlanmıştır.

Uygulamayı canlıya almadan önce sadece şu **3 adımı (yaklaşık 5–10 dk)** yapman yeterlidir:

---

## 1. Firebase Bağlantısı (GA4 + Crashlytics)

1. [Firebase Console](https://console.firebase.google.com) üzerinde yeni proje oluştur (ör. `src-sinav-roas`) ve **Google Analytics'i açık** bırak.
2. **Android Uygulaması Ekle** → Paket adı (Application ID) birebir şu olmalı:
   ```text
   com.ppoyrazapps.srcsinav
   ```
3. İndirdiğin **`google-services.json`** dosyasını doğrudan şu klasöre koy:
   ```text
   android/app/google-services.json
   ```
   *(Gradle dosyası bu dosyayı algıladığı anda `com.google.gms.google-services` ve `com.google.firebase.crashlytics` eklentilerini otomatik aktif eder!)*
4. *(Opsiyonel — iOS ve Web için de Firebase istersen)* terminalden:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```
   Bu komut `lib/firebase_options.dart` dosyasını canlı anahtarlarınla otomatik günceller.

---

## 2. Google Play Console Uygulama İçi Ürünlerin (SKU) Tanımlanması

Google Play Console → Uygulaman → **Para kazanma (Monetize)** altında şu **4 ürün ID'sini** birebir aynı isimle oluştur:

| Ürün ID (`SKU`) | Tür | Önerilen TR Fiyatı | Açıklama |
|---|---|---|---|
| `src_weekly_pro` | **Abonelik (Subscription)** | **₺59,99 / hafta** | Haftalık Acil Paket |
| `src_pass_pack_179` | **Tek Seferlik Ürün (In-app product)** | **₺179,99** | Sınavı Geçme Paketi (A/B Varyant A) |
| `src_pass_pack_149` | **Tek Seferlik Ürün (In-app product)** | **₺149,99** | Sınavı Geçme Paketi (A/B Varyant B) |
| `src_all_lifetime_249` | **Tek Seferlik Ürün (In-app product)** | **₺249,99** | Tüm Belgeler Ömür Boyu (SRC 1-5 + Kurye) |

- **Canlı Test İçin:** Google Play Console → *Kurulum → Lisans Testi* kısmına kendi Gmail adresini ekle ve uygulamayı **Dahili Test (Internal Testing)** kanalına yükleyip indir. Gerçek karttan para çekilmeden Google Play test kartıyla uçtan uca satın alma ve geri yüklemeyi doğrulayabilirsin.
- **Önemli Güvence:** Kodda `InAppPurchase.instance.completePurchase(details)` onayı otomatik çağrıldığı için Google Play 3 gün sonra otomatik iade yapmaz.

---

## 3. Google Ads (`3994367193`) tROAS & Taichi Bağlantısı

1. Firebase Console → **Proje Ayarları → Entegrasyonlar → Google Ads** → Hesap ID **`3994367193`** ile bağla.
2. Firebase **Analytics → Olaylar** ekranında şu olayları **Önemli Olay (Conversion)** olarak işaretle:
   - `purchase` *(otomatik `logPurchase` ile `value` + `TRY` gönderilir — **DİKKAT:** Google Play ↔ Firebase bağlıysa Play'in otomatik `in_app_purchase` olayıyla birlikte ikisini birden Google Ads'te Birincil yapma, çift sayım olur!)*
   - `ad_impression` *(AdMob ↔ Firebase bağlantısıyla SDK tarafından otomatik toplanır; Dart kodu çift sayımı önlemek için bu olayı manuel göndermez)*
   - `troas_ad_rev_milestone` *(Taichi kümülatif reklam geliri eşiği — varsayılan \$0.05 USD eşdeğeri; TRY/USD/EUR yerel para birimiyle gönderilir)*
   - `troas_ad_count_milestone` *(Taichi 10 reklam gösterimi eşiği)*
   - `exam_completed` *(Faz 1 sinyal toplama için)*
3. Google Ads → **Hedefler → Dönüşümler → Yeni Dönüşüm İşlemi → Uygulama → Google Analytics 4 Mülkleri** üzerinden bu dönüşümleri içe aktar ve Google App Campaigns kampanyanı **tROAS** hedefine bağla!

---

## 4. AdMob Çok Formatlı Reklamlar + Firebase Remote Config (10 Dk Geçici PRO)

`google_mobile_ads` ve `firebase_remote_config` SDK'ları tam entegredir:
- **Debug derlemelerinde (`kDebugMode`):** Google'ın resmi Android **Test Ad Unit ID**'leri otomatik çözülür; tüm yerleşimler (App Open, Adaptive/Collapsible Banner, Home/Guide/Result Native, Post-Exam Interstitial, Rewarded 10 Dk Geçici PRO) emülatörde canlı test edilebilir.
- **Release derlemelerinde (`!kDebugMode`):** Test ID'leri **asla kullanılmaz**. Canlı AdMob ID'leri verilmeden release derlendiğinde reklamlar otomatik kapalı (`adsEnabled = false`) kalır.

### Adım 4.1 — AdMob Uygulama Kimliği & 6 Reklam Birimi ID'si
1. `android/admob.properties` dosyası oluşturup gerçek AdMob Uygulama Kimliğinizi yazın (`.gitignore`'a eklidir):
   ```properties
   admobAppId=ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY
   ```
2. AdMob Console'da şu **6 reklam birimini** oluşturun ve derlerken `--dart-define` ile verin (veya `lib/services/roas_services.dart` içindeki `_live*` sabitlerine yazın):
   ```bash
   flutter build appbundle --release \
     --dart-define=ADMOB_ANDROID_APP_OPEN_ID=ca-app-pub-XXXX/1111111111 \
     --dart-define=ADMOB_ANDROID_BANNER_ID=ca-app-pub-XXXX/2222222222 \
     --dart-define=ADMOB_ANDROID_HOME_NATIVE_ID=ca-app-pub-XXXX/3333333333 \
     --dart-define=ADMOB_ANDROID_GUIDE_NATIVE_ID=ca-app-pub-XXXX/4444444444 \
     --dart-define=ADMOB_ANDROID_INTERSTITIAL_ID=ca-app-pub-XXXX/5555555555 \
     --dart-define=ADMOB_ANDROID_REWARDED_ID=ca-app-pub-XXXX/6666666666
   ```

### Adım 4.2 — Firebase Remote Config Parametreleri (İsteğe Bağlı Uzaktan Yönetim)
Uygulama güncellemesi yayınlamadan tüm reklam yoğunluğunu ve 10 dk Geçici PRO döngüsünü Firebase Console → **Remote Config** üzerinden yönetebilirsiniz (varsayılan değerler kodda tanımlıdır):

| Remote Config Anahtarı | Varsayılan | Açıklama |
|---|---|---|
| `ads_master_enabled` | `true` | Acil durum ana şalteri (`false` tüm reklamları anında kapatır) |
| `home_banner_mode` | `1` | `0`: kapalı, `1`: Anchored Adaptive, `2`: Collapsible Banner |
| `collapsible_banner_every_n` | `2` | Mod 2'de kaç banner yüklemesinde bir collapsible isteneceği |
| `home_native_enabled` | `true` | Ana sayfa Native kartı aç/kapat |
| `home_top_sticky_native` | `false` | `true` yapılırsa Ana Sayfa Native kartını Hero üstüne sabitler |
| `guide_native_enabled` | `true` | Rehber & Soru Ara liste içi Native reklam |
| `result_native_enabled` | `true` | Sınav Sonucu ekranı Native reklam |
| `app_open_enabled` | `true` | Arka plandan dönüşte (warm resume) App Open reklam |
| `app_open_min_bg_seconds` | `45` | App Open için minimum arka plan süresi (sn) |
| `app_open_cooldown_seconds` | `180` | İki App Open arası minimum bekleme (sn) |
| `inter_post_exam_enabled` | `true` | Sınav bitişi Geçiş (Interstitial) reklamı |
| `inter_post_exam_cooldown_sec` | `240` | İki geçiş reklamı arası minimum süre (sn) |
| `inter_quick_test_every_n` | `2` | Hızlı Test / Konu Testi'nde her N testte bir geçiş |
| `rewarded_temp_pro_enabled` | `true` | Ödüllü video ile Geçici PRO döngüsü |
| `rewarded_temp_pro_minutes` | `10` | **Geçici PRO süresi (dk)** — varsayılan **10 dk** |
| `offer_on_paywall_close` | `true` | Paywall kapatıldığında Exit-Intent Geçici PRO teklifi |
| `offer_paywall_close_cooldown_h` | `24` | Exit-Intent teklifinin tekrar gösterilme aralığı (saat) |
| `paywall_show_comparison_matrix` | `true` | Paywall'da `PRO vs Ücretsiz` karşılaştırma tablosu |
| `paywall_after_onboarding` | `true` | Onboarding bitişinde otomatik Paywall açılışı (D0 ROAS) |
| `paywall_after_first_exam` | `true` | İlk deneme sınavı sonrası (<70 puan) tek seferlik Paywall |
| `taichi_revenue_threshold_usd` | `0.05` | `troas_ad_rev_milestone` kümülatif USD eşiği |
| `taichi_ad_count_threshold` | `10` | `troas_ad_count_milestone` toplam gösterim eşiği |

---

## 5. Release İmzalama (`upload-keystore.jks`) ve `.aab` Derleme

Google Play Console için imzalı `.aab` almak üzere (Android SDK kurulu ortamda):

1. Yükleme anahtarı oluşturun *(şifreleri ve `.jks` dosyasını mutlaka güvenli yedekleyin)*:
   ```bash
   keytool -genkey -v -keystore android/app/upload-keystore.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. `android/key.properties` dosyasını oluşturun (`.gitignore`'a eklidir):
   ```properties
   storePassword=SIFRENIZ
   keyPassword=SIFRENIZ
   keyAlias=upload
   storeFile=upload-keystore.jks
   ```
3. İmzalı Google Play paketini derleyin:
   ```bash
   flutter build appbundle --release
   ```
   Çıktı dosyası: `build/app/outputs/bundle/release/app-release.aab`
