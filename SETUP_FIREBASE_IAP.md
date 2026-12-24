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

## 3. Google Ads (`3994367193`) tROAS Bağlantısı

1. Firebase Console → **Proje Ayarları → Entegrasyonlar → Google Ads** → Hesap ID **`3994367193`** ile bağla.
2. Firebase **Analytics → Olaylar** ekranında şu olayları **Önemli Olay (Conversion)** olarak işaretle:
   - `purchase` *(otomatik `logPurchase` ile `value` + `TRY` gönderilir)*
   - `ad_impression` *(ödüllü ve geçiş reklamı gelir değeri)*
   - `exam_completed` *(Faz 1 sinyal toplama için)*
3. Google Ads → **Hedefler → Dönüşümler → Yeni Dönüşüm İşlemi → Uygulama → Google Analytics 4 Mülkleri** üzerinden bu 3 dönüşümü içe aktar ve Google App Campaigns kampanyanı **tROAS** hedefine bağla!

---

## 4. AdMob SDK'sını İleride Aktif Etme (Şu An Kapalı)

`google_mobile_ads` paketi projeye kurulu ve `AdMonetizationService` içine tam entegredir; ancak **`AdMonetizationService.defaultAdsEnabled = false`** olduğu için şu an hiçbir reklam gösterilmez ve sahte `ad_impression` olayı gönderilmez.

Reklamları açmaya hazır olduğunuzda yalnızca şu **3 adımı** yapmanız yeterli:
1. `android/admob.properties` dosyası oluşturup gerçek AdMob Uygulama Kimliğinizi yazın (`.gitignore`'a eklidir):
   ```properties
   admobAppId=ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY
   ```
2. `lib/services/roas_services.dart` içinde `_liveAndroidInterstitialId` ve `_liveAndroidRewardedId` varsayılanlarına gerçek reklam birimi ID'lerinizi yazın (veya derlerken `--dart-define=ADMOB_ANDROID_INTERSTITIAL_ID=... --dart-define=ADMOB_ANDROID_REWARDED_ID=...` verin).
3. `lib/services/roas_services.dart` içinde `defaultAdsEnabled = true;` yapın. *"1 Kısa Video İzle"* butonları, sınav sonu geçiş reklamları ve gerçek ILRD (`onPaidEvent`) ciro loglaması otomatik devreye girer.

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
