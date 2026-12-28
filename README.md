<div align="center">

<img src="docs/logo.png" width="140" alt="DynamicNotchly logosu">

# DynamicNotchly

macOS çentiği için Dynamic Island deneyimi.<br>
Müzik çalarken, AirPods bağlanınca, dosya sürüklerken ve indirme yaparken genişler; içerik yokken de çentikte ince bir ada olarak kalır.

<img src="docs/music.gif" width="820" alt="Müzik başlayınca ada çentikten açılıyor, imleç üzerine gelince büyüyüp oynatma düğmelerini gösteriyor">

</div>

## Genel Bakış

DynamicNotchly, macOS'un çentikli MacBook ekranlarındaki boşluğu işlevsel bir bildirim ve kontrol alanına dönüştürür. Ada varsayılan olarak her zaman görünür kalır; içerik yokken sade bir işaret gösterir, müzik veya başka bir içerik başladığında genişler. İstenirse Genel ayarlarından tamamen gizlenebilir.

Bu depo, uygulamanın SwiftUI/AppKit kaynak kodunu, yerel derleme betiklerini ve uygulama simgesini içerir.

## Özellikler

### Müzik

- Spotify ve Apple Music çalmaya başladığında albüm kapağı ve hareketli ses çubukları gösterilir.
- Çentiğin iki yanında sürekli açık kalan görünüm varsayılan olarak yalnızca Spotify ve YouTube çalarken çıkar. TikTok, Instagram ve diğer sesler çalarken ada çentiğe çekilir, üzerine gelince açılır. Her kaynak Müzik ayarlarından ayrı ayrı açılıp kapatılabilir.
- Tarayıcılardaki YouTube videoları, QuickTime, Podcast'ler ve diğer sistem medya kaynakları da desteklenir.
- İmleci adanın üzerine getirince parça bilgisi, ilerleme çubuğu, oynatma düğmeleri ve Mac'in ses düzeyi çubuğu açılır.
- İmleç adanın üzerindeyken iki parmakla sola kaydırmak sonraki parçaya, sağa kaydırmak önceki parçaya geçer.
- Vurgu rengi albüm kapağından alınabilir veya sabit bir renk seçilebilir.

### AirPods

AirPods bağlandığında model, kulaklık şarjı ve kutu şarjı gösterilir. Bluetooth taraması veya Bluetooth izni gerekmez.

<div align="center">
<img src="docs/airpods.gif" width="720" alt="AirPods Pro bağlanınca ada açılıp kulaklık ve kutu şarjını gösteriyor">
</div>

### Dosya Rafı ve AirDrop

- Bir dosyayı çentiğin yakınına sürükleyin; ada açılır ve dosya rafta bekletilebilir.
- Ada açıldığında çentiğin solundaki düğme müziğe, sağındaki düğme dosya rafına geçer.
- Tarayıcıdaki resimler ve Fotoğraflar uygulamasındaki fotoğraflar doğrudan sürüklenebilir.
- Dosyalar raftan tek tek veya toplu olarak başka bir yere sürüklenebilir.
- AirDrop kutusuna bırakılan dosyalar doğrudan gönderilir.
- Raftan bir klasöre sürüklenen dosya için taşıma, kopyalama veya kısayol oluşturma davranışı seçilebilir.
- Raf, dosyaların yalnızca başvurularını tutar; kaynak dosyaları kopyalamaz veya silmez. Diskte aslı olmayan geçici görseller bir gün sonra temizlenir.

<div align="center">
<img src="docs/shelf.gif" width="720" alt="Dosyalar çentiğe sürüklenip rafa bırakılıyor, ardından AirDrop kutusu vurgulanıyor">
</div>

### İndirici

YouTube, Instagram, X, TikTok ve [yt-dlp'nin desteklediği diğer sitelerdeki](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md) videoları veya sesleri bağlantı üzerinden indirir.

- Bağlantıyı kopyalayıp `⌃⌥D` tuşlarına basın veya adadaki indirme düğmesini kullanın. Kutu panodaki bağlantıyla dolar; `Return` ile indirme başlar.
- İlerleme, hız ve kalan süre çentikte gösterilir. Müzik çalarken ilerleme küçük adanın altında ince bir çizgi olarak görünür.
- Video kalitesi (en iyi uyumlu, 4K, 1080p, 720p, 480p) ve ses biçimi (kapaklı MP3 veya WAV) seçilebilir.
- Tamamlanan dosya dosya rafına eklenebilir.
- Giriş gerektiren Instagram ve X gönderileri için tarayıcı çerezleri kullanılabilir.
- Spotify parça, albüm, çalma listesi ve sanatçı bağlantıları desteklenir. Parça bilgisi Spotify'ın herkese açık embed sayfasından alınır; ses, YouTube'da eşleşen kayıttan indirilir. DRM korumalı içerik çözülmez; albüm ve çalma listeleri parçalara ayrılır.

İndirme işlemini [yt-dlp](https://github.com/yt-dlp/yt-dlp) yapar. Sistemde kurulu değilse ilk kullanımda resmî sürüm uygulamanın kendi klasörüne indirilir, SHA-256 özetiyle doğrulanır ve güncel tutulur. En yüksek kalite, MP3 ve WAV dönüşümü için ffmpeg; YouTube indirmeleri için deno gerekir. İkisi de Ayarlar > İndirici bölümünden Homebrew ile kurulabilir:

```bash
brew install ffmpeg deno
```

Tarayıcıdan tek tıkla indirme için aşağıdaki satırı yer imi olarak ekleyin. Bir video sayfasındayken yer imine tıklamak indirmeyi başlatır. `kind=audio` eklenirse MP3, `format=wav` eklenirse WAV indirilir:

```text
javascript:location.href='dynamicnotchly://download?url='+encodeURIComponent(location.href)
```

### Her Zaman Görünür

Ada, gösterilecek içerik olmadığında da çentikte kalabilir. Bu mod varsayılan olarak açıktır ve Genel ayarlarından kapatılabilir. Boş adanın üzerine gelindiğinde veya adaya tıklandığında hızlı işlemler görünümü açılır; buradan bağlantıdan indirme veya ayarlar başlatılabilir. Müzik, raf ya da indirme içeriği varsa ilgili görünüm açılır. Yanlarda gösterilmeyen bir ses varken ada bu mod açıkken de çentiğe çekilir.

### Özelleştirme

Boyut, renk, kenar çizgisi, gölge, arka plan ışıması, animasyon karakteri ve hızı ayarlanabilir. Değişiklikler kaydedilmeden doğrudan adaya yansır.

<div align="center">
<img src="docs/customize.gif" width="720" alt="Ayarlar değiştikçe adanın ışıması, kenar çizgisi, genişliği ve içeriği değişiyor">
</div>

## Ekran Görüntüleri

<div align="center">
<img src="docs/settings-music.png" width="48%" alt="Müzik ayarları">
<img src="docs/settings-airpods.png" width="48%" alt="AirPods ayarları">
<img src="docs/settings-shelf.png" width="48%" alt="Dosya rafı ayarları">
<img src="docs/settings-appearance.png" width="48%" alt="Görünüm ayarları">
</div>

## Kurulum

Gerekenler:

- macOS 14 veya üzeri
- Çentikli bir MacBook
- Xcode ve komut satırı araçları

```bash
git clone https://github.com/tabo1337/DynamicNotchly.git
cd DynamicNotchly
./build.sh
mv DynamicNotchly.app /Applications/
open /Applications/DynamicNotchly.app
```

İlk açılışta macOS, Spotify veya Apple Music'i kontrol etmek için izin isteyebilir. Oynatma düğmeleri ve ileri sarma bu izne bağlıdır. Tarayıcıda bir şey çalarken istenen Safari ya da Chrome izni, çalanın YouTube olup olmadığını sekme başlıklarından anlamak içindir.

`build.sh` bu Mac'e özel bir imza sertifikası oluşturur ve sertifikayı `~/Library/Keychains/DynamicNotchly-Signing.keychain-db` anahtar zincirinde saklar. Uygulama her derlemede aynı sertifikayla imzalandığı için macOS'un verdiği izinler yeniden derlemede korunur. Anahtar zinciri silinirse bir sonraki derlemede yeni bir sertifika oluşturulur.

Dağıtım için DMG oluşturmak:

```bash
./scripts/make-dmg.sh
```

Çıktı `dist/DynamicNotchly-<sürüm>.dmg` olarak oluşur.

## Ayarlar

Adaya sağ tıklayıp **Ayarlar…** seçeneğini kullanın veya uygulamayı yeniden açın. Pencerenin üstündeki canlı önizleme gerçek adanın aynısıdır.

| Sayfa | Seçenekler |
| --- | --- |
| Müzik | Kaynak seçimi, duraklatınca davranış, ses çubukları veya kalan süre, vurgu rengi, arka plan ışıması |
| AirPods | Küçük veya ayrıntılı görünüm, halka veya yüzde göstergesi, ekranda kalma süresi |
| Dosya Rafı | AirDrop kutusu, dışarı sürükleyince taşıma, kopyalama veya kısayol, dosyanın raftan kalkması, küçük raf simgesi |
| İndirici | Varsayılan tür ve kalite, kayıt klasörü, biten indirmeyi rafa ekleme, `⌃⌥D` kısayolu, tarayıcı çerezleri, yt-dlp/ffmpeg/deno kurulumu |
| Görünüm | Genişlik ve yükseklik, kenar çizgisi, gölge, animasyon karakteri ve hızı |
| Etkileşim | Üzerine gelince veya tıklayınca büyüme, bekleme süresi, kaydırarak parça değiştirme, dokunsal titreşim |
| Genel | Girişte başlatma, menü çubuğu simgesi, ada her zaman görünsün, tam ekranda gizleme, sıfırlama |

## Nasıl Çalışır?

| Konu | Yaklaşım |
| --- | --- |
| Müzik algılama | Oynatıcıların yayınladığı sistem bildirimleri dinlenir; arka planda sürekli sorgulama yapılmaz. |
| Sistem medyası | Spotify ve Apple Music dışındaki kaynaklar `Bridge/MediaBridge.m` üzerinden okunur; bilgi harici bir süreçte toplanır. |
| AirPods algılama | Ses sistemine eklenen yeni aygıtlar izlenir; Bluetooth taraması yapılmaz. |
| Dosya algılama | Sürükleme panosu yalnızca imleç çentiğe yakınken okunur; ek izin gerekmez. |
| Animasyon | Boyut, köşe ve içerik aynı yay (spring) hareketine bağlıdır. "Hareketi azalt" ayarına uyar. |
| Performans | Ses çubukları Core Animation'da çalışır; ada küçükken işlemci kullanımı düşüktür. |
| Görünürlük | Ada varsayılan olarak açık kalır; tam ekran gizleme veya "Ada her zaman görünsün" ayarı kapatıldığında yalnızca içerik olduğunda görünür. |
| İndirme | yt-dlp ayrı bir süreç olarak çalışır ve ilerleme satır satır okunur. İndirici kullanılmadıkça arka planda işlem başlatılmaz. |

## Gizlilik

Hesap, telemetri veya analitik yoktur. Ağ istekleri yalnızca Spotify kapaklarını almak, kullanıcının başlattığı indirmeleri gerçekleştirmek ve yt-dlp'yi GitHub üzerinden indirip güncellemek için yapılır.

## Proje Yapısı

| Dosya | Görevi |
| --- | --- |
| `Sources/Players.swift`, `Sources/NowPlaying.swift` | Çalan içeriği izler, oynatıcıları kontrol eder |
| `Sources/MediaBridge.swift`, `Bridge/MediaBridge.m` | Sistem medyası bilgisini okur ve kontrol komutlarını iletir |
| `Sources/AirPods.swift`, `Sources/AirPodsView.swift` | AirPods bağlantısını ve şarjını algılar |
| `Sources/Shelf.swift`, `Sources/ShelfView.swift` | Dosya rafı, AirDrop ve sürükleme algılama |
| `Sources/DropImporter.swift` | Tarayıcı ve Fotoğraflar'dan gelen içeriği dosyaya çevirir |
| `Sources/Downloader.swift`, `Sources/DownloadView.swift` | yt-dlp ile indirme, araç kurulumu, kısayol, bağlantı kutusu ve indirme listesi |
| `Sources/IslandController.swift` | Adanın ne zaman görüneceğine karar verir, pencereyi ve imleci yönetir |
| `Sources/IslandModel.swift` | Durumlar, ölçüler, animasyon yayları ve çentik biçimi |
| `Sources/IslandView.swift`, `Sources/BarsView.swift` | Ada görünümü ve ses çubukları |
| `Sources/Preferences.swift`, `Sources/SettingsView.swift` | Tercihler ve ayarlar penceresi |
| `Sources/main.swift` | Uygulama yaşam döngüsü, menü, URL şeması ve otomatik başlatma |
| `scripts/make-icon.swift` | Uygulama simgesini çizer |
| `scripts/make-dmg.sh` | Dağıtım DMG'sini oluşturur |

## Lisans

[MIT](LICENSE)

DynamicNotchly'ın Apple veya Spotify ile bir bağlantısı yoktur. AirPods, Apple Music, MacBook ve Dynamic Island, Apple Inc.'in ticari markalarıdır.
