# WallEngine Sync (Windows)

Windows 10 ve Windows 11 ortamlarında **ek hiçbir kurulum (Python, .NET, Git vb.) gerektirmeden** out-of-the-box kurulup çalışabilen küçük senkronizasyon uygulamasıdır.

## Ne Yapar?

1. Kaynak olarak `https://github.com/ilhamiylmz/wallengine/tree/main/Papers` klasörüne gider.
2. İşletim sistemi sürücüsünde `{os drive}\Papers` (genellikle `C:\Papers`) klasörünü kontrol eder; yoksa oluşturur.
3. `Papers` klasöründe **aynı isimde zaten bulunan dosyaları yeniden indirmez**, yalnızca yeni eklenen dosyaları indirir.
4. Dosyaları önce geçici `.downloading` dosyasına indirip işlem tamamlanınca gerçek adına taşır; böylece bağlantı kesilse bile bozuk/yarım dosya bırakmaz.

## Kurulum (Tek Tıkla)

1. `WallEngineSync` klasöründeki **`Install.bat`** dosyasına çift tıklayın.
2. Kurulum yönetici izni gerektirmeden `%LOCALAPPDATA%\WallEngineSync` altına yapılır.
3. **Masaüstü** ve **Başlat Menüsü** kısayolları ile **Windows Yüklü Uygulamalar (Program Ekle/Kaldır)** kaydı otomatik oluşturulur.
4. İsterseniz kurulum sırasında Windows açılışında arka planda otomatik senkronizasyon seçeneğini de aktif edebilirsiniz.

## Kurulumsuz (Taşınabilir) Çalıştırma

Kurulum yapmak istemezseniz doğrudan **`WallEngineSync.bat`** dosyasına çift tıklayarak uygulamayı anında çalıştırabilirsiniz.

## Komut Satırı Seçenekleri

```bat
WallEngineSync.bat -NoPause
WallEngineSync.bat -Silent
WallEngineSync.bat -TargetDir "D:\Papers"
WallEngineSync.bat -RepoUrl "https://github.com/ilhamiylmz/wallengine/tree/main/Papers"
```

- `-NoPause`: İşlem sonunda tuşa basılmasını beklemeden kapanır.
- `-Silent`: Sessiz modda çalışır (çıktılar `%LOCALAPPDATA%\WallEngineSync\sync.log` dosyasına yazılır).
- `-TargetDir`: Varsayılan `{os drive}\Papers` yerine özel hedef klasör belirtmenizi sağlar.
- `-Retries`: Geçici ağ hatalarında dosya başına deneme sayısı (varsayılan: `3`).

## Kaldırma

- Windows **Ayarlar > Yüklü uygulamalar** üzerinden **WallEngine Sync** uygulamasını kaldırabilir veya `Uninstall.bat` dosyasını çalıştırabilirsiniz.
- Kaldırma işlemi indirilen duvar kağıtlarının bulunduğu `Papers` klasörüne dokunmaz.

## Notlar

- GitHub API kimlik doğrulamasız saatte 60 listeleme isteğine izin verir (her senkronizasyon yalnızca 1 listeleme isteği harcar; dosya indirmeleri `raw.githubusercontent.com` üzerinden yapılır ve limite takılmaz). İsteğe bağlı olarak `GITHUB_TOKEN` ortam değişkeni tanımlanabilir.

