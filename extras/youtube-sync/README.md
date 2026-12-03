# PhoneBox YouTube Sync

Brave'de (veya Chrome / Edge) bağladığınız YouTube sekmesini PhoneBox telefonunda aynı anda gösterir:
aynı video, aynı saniye. Ses PC'den gelir, telefon varsayılan olarak sessizdir.

- Oynat / durdur, ileri-geri sarma ve hız telefona yansır.
- Telefondaki panelde **⏮ ⏭** bağlı sekmeyi önceki / sonraki videoya geçirir, **🔇/🔊** telefonun sesini açar/kapatır.
- Kurulum, panelin **Snip** kısayolunu (Snagit kuruluysa) Snagit'e bağlar.
- PhoneBox ayarlar sayfasının üst çubuğuna, dil menüsünün soluna **🧩** düğmesi eklenir: tarayıcının eklentiler
  sayfasını açar (düğme eklentiden gelir; eklenti yüklü tarayıcıda görünür).

## Kurulum (tek komut)

Normal bir PowerShell penceresinde (yönetici olarak değil):

```powershell
irm https://raw.githubusercontent.com/fatihkaraguzel95/phonebox/youtube-sync/extras/youtube-sync/install.ps1 | iex
```

Komut sırayla:

1. PhoneBox'ı kurar (ajan, adb, telefona uygulama). Telefonda önce USB hata ayıklamayı açın.
2. Eşitleme sunucusunu ve eklentiyi `%LOCALAPPDATA%\PhoneBox\youtube-sync` klasörüne kopyalar, şimdi ve her
   oturum açılışında başlatır.
3. Snagit kuruluysa Snip kısayolunu Snagit'e bağlar.
4. Tarayıcının eklentiler sayfasını ve eklenti klasörünü açar.

PhoneBox zaten kuruluysa: `... install.ps1` dosyasını indirip `-SkipPhoneBox` ile çalıştırın.

### Eklentiyi bir kez yükleyin

Tarayıcılar mağaza dışı bir eklentinin betikle kurulmasına izin vermez:

1. `brave://extensions` (Chrome: `chrome://extensions`) sayfasında **Geliştirici modu**'nu açın.
2. **Paketlenmemiş öğe yükle** › `%LOCALAPPDATA%\PhoneBox\youtube-sync\extension`
3. **PhoneBox YouTube Sync**'i araç çubuğuna sabitleyin.

## Kullanım

YouTube sekmesinde eklenti düğmesine basın (yeşil **ON**). Telefon YouTube sayfasına geçer ve o sekmeyi izler.
Bağlantıyı kesmek için düğmeye tekrar basın veya sekmeyi kapatın.

## Nasıl çalışır

- `extension/`: bağlı sekmedeki oynatıcının durumunu (video, saniye, durdu mu, hız) saniyede bir
  `http://localhost:8766`'ya gönderir; telefondan gelen "sonraki" komutunu sekmede uygular.
- `phonebox-yt-server.ps1`: durumu tutar ve `/player` sayfasını sunar. Telefon bu sayfaya USB üzerinden
  `adb reverse tcp:8766 tcp:8766` ile ulaşır (sunucu bunu 10 saniyede bir kontrol eder). Bağlanınca PhoneBox'ta
  tam ekran bir Custom HTML widget'ı olan **YouTube** sayfasını oluşturur ve telefonu o sayfaya geçirir.
- `/player`: YouTube IFrame API ile videoyu oynatır, PC'nin 0,8 saniyeden fazla önünde/gerisinde kalırsa sarar.

## Sınırlar

- Telefon USB ile bağlı olmalı; yalnız Wi-Fi ile çalışmaz.
- Telefon PC'nin yaklaşık bir saniye gerisinde kalabilir.
- Reklam sırasında telefon bekler. Gömülmeyi kapatan videolar telefonda açılmaz.
- Sunucu yalnız bu bilgisayardan erişilebilir (`localhost`); durum bildirimi yalnız tarayıcı eklentisinden,
  "sonraki" komutu yalnız oynatıcı sayfasından kabul edilir.

## Kaldırma

```powershell
Remove-Item "$([Environment]::GetFolderPath('Startup'))\PhoneBox YouTube.lnk"
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? CommandLine -like '*phonebox-yt-server.ps1*' | % { Stop-Process -Id $_.ProcessId }
Remove-Item -Recurse "$env:LOCALAPPDATA\PhoneBox\youtube-sync"
```

Eklentiyi tarayıcının eklentiler sayfasından kaldırın.
