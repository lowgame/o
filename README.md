# o

> Central Hub for Family O Applications (`clippo`, `doto`, `pomo`, `writo`).

`o`, macOS menü çubuğunda (status bar) yer alan, `family-o` ekosistemindeki tüm ürünleri tek bir merkezden yöneten, minimalist bir menubar uygulamasıdır.

## Yetenekler

- **Menü Çubuğu Sadeleştirmesi:** Sistemde `o` çalışırken diğer 4 uygulamanın menü çubuğu simgeleri gizlenir, tüm erişim tek bir "o" simgesi altından sağlanır.
- **Canlı Durum ve İstatistikler:** Her uygulamanın açık/kapalı durumu ve canlı verisi (pano öge sayısı, bekleyen görev sayısı, seans sayısı, not sayısı) tek bakışta görünür.
- **Hızlı Erişim ve Kısayollar:** `1` (Clippo), `2` (Doto), `3` (Pomo), `4` (Writo) tuşlarıyla doğrudan ilgili arayüz açılır.
- **Merkezi iCloud Senkronizasyonu (`⌘S`):** Tek tuşla tüm uygulamaların verileri anında iCloud Drive'a yedeklenir ve ekranda mikro-HUD geri bildirimi gösterilir.
- **Toplu Yönetim:** Tek tıkla tüm ürünleri başlatma veya kapatma.
- **Başlangıçta Aç:** macOS açılışında otomatik başlatma desteği (`SMAppService`).

## Tasarım Prensipleri

- **Katı 3 Renk Kuralı:** Yalnızca Siyah, Gri ve Beyaz (Achromatik).
- **Liquid Glass:** Doğal macOS saydamlığı ve derinliği.
- **Sıfır Dış Bağımlılık:** Tamamen yerel Swift, AppKit ve SwiftUI.
