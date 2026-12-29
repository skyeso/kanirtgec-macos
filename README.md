# Kanırtgeç

Apple Silicon ve macOS 13 ve üstü için Türkçe uygulama kaldırıcı. Uygulamayla ilişkili dosyaları, servisleri ve izinleri kaldırmadan önce gösterir. Eski Kalıntı Avcısı, bozuk servisleri ve sahibi bulunamayan dosyaları tarar. Paylaşılan öğeleri korur.

## Homebrew ile kurulum

```sh
brew tap skyeso/tap
brew install --cask skyeso/tap/kanirtgec
```

Ad-hoc imza nedeniyle macOS açılışı engellerse önce paketin kaynağını ve sürüm sayfasındaki SHA256 özetini doğrulayın. Yalnızca güvendiğiniz kopyada gerekirse `xattr -cr /Applications/Kanirtgec.app` komutunu çalıştırın. Bu komut karantina dahil tüm genişletilmiş öznitelikleri temizler.

## Kaynak koddan derleme

```sh
swift test
./build.sh
open build/Kanirtgec.app
build/Kanirtgec.app/Contents/MacOS/Kanirtgec --scan
```

Testler için Swift Testing içeren Swift 6 veya üstü gerekir. Yerel kod imzalama kimliği yoksa betik ad-hoc imza kullanır. Bu durumda her derlemeden sonra Tam Disk Erişimi’ni yeniden vermeniz gerekebilir.

## Kullanım

- İlk açılışta System Events için Otomasyon izni istenir. Eksik izinleri üst çubuktan açıp “Yeniden Denetle”ye basın. Kanırtgeç, Erişilebilirlik veya Giriş İzleme izni istemez.
- Klasik oturum açma kayıtları paket yoluyla veya tam uygulama adıyla eşleştirilir. Seçtiğiniz kayıtlar paket taşınmadan kaldırılır ve liste tekrar okunur. System Events’in göstermediği kayıtları “Oturum Açma Öğeleri” düğmesinden denetleyebilirsiniz.
- Uygulamayı seçin veya pencereye sürükleyin. Kimlik, yardımcılar, işlemler ve izinler için ayrıntıları açın. Kaldırmadan önce seçili yolları kontrol edin.
- Klasör seçildiğinde gizli dosyalar ve alt klasörler de işleme girer. Boyut, diskte ayrılan alanı gösterir. Dosyalarda `totalFileAllocatedSize`, bu değer okunamazsa ve bağlantılarda ayrılan disk blokları kullanılır. Bağlantı hedeflerine dokunulmaz. Bir bağlama noktası saptanırsa işlem engellenir.
- Yalnız adla eşleşenler, doğrulanamayanlar ve Data/Documents içinde dosya bulunan kapsayıcılar seçilmeden gösterilir. Yönetici izniyle yeni bir boyut hesaplanırsa kaldırma başlamadan tekrar onay istenir.
- İki sekme de yardım önbelleğindeki sürümlü kayıtları, Apple önbelleklerindeki paket kimliğiyle adlandırılmış öğeleri ve son belge listelerini denetler. Yalnızca eşleşen öğe işlem kapsamına girer.
- Son belge kayıtları ve çökme raporları dosya olarak gösterilir. Üst klasörleri ve son belgeler listesinde adı geçen asıl belgeler korunur.
- Avcıda otomatik tarama veya en az üç karakterle elle arama yapın. Tümünü Seç yalnızca işlem yapılabilen kırmızı satırları seçer. Bir eşleşme, dosyanın güvenle kaldırılabileceğini kanıtlamaz.
- Çöp Sepeti yalnızca dosyalara uygulanır. İzin sıfırlama, oturum açma kayıtları, makbuzlar ve ayrıca seçilen anahtar zinciri kayıtları Çöp Sepeti’nden geri alınamaz.
- Arka plan kayıtları yalnızca “Arka Plan Kayıtlarını Tara (parola ister)” düğmesiyle okunur. Başarılı sorgu oturum boyunca bellekte tutulur. İptal edilen sorgu kendiliğinden tekrarlanmaz. Yeni kayıtları görmek için uygulamayı yeniden açıp düğmeye basın. `--scan` bu sorguyu çalıştırmaz.
- İzinler uygulama, uygulama uzantısı, XPC servisi ve gömülü oturum açma uygulamalarının kimlikleri için sıfırlanır. Paylaşılan öğeler sonuçta “Bilerek bırakılanlar” altında gösterilir.
- Yönetici yetkisi gerektirmeyen işlemler için parola istenmez. Korumalı işlemler için toplu yönetici izni alınır. Dosya ve otomasyon izinlerini macOS yönetir. İşlem günlüğü `~/Library/Logs/Kanirtgec.log` dosyasına yazılır.
- Sistem uzantılarında üreticinin kaldırma aracını kullanın. İlişkili servis dosyası olmayan arka plan kaydını Sistem Ayarları’nda denetleyin. Kanırtgeç arka plan kayıtlarını topluca sıfırlamaz.
- `--scan` yalnızca tarar. Erişilemeyen konumlar, bağlı olmayan diskler, okunamayan izinler ve eksik uygulama bilgileri sonuçları sınırlayabilir.
