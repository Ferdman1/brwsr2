using Gtk;
using WebKit;

public class DistroBrowser : Gtk.Application {
    public DistroBrowser () {
        Object (
            application_id: "org.mydistro.browser",
            flags: ApplicationFlags.DEFAULT_FLAGS
        );
    }

    protected override void activate () {
        var window = new ApplicationWindow (this);
        window.title = "MyDistro Browser";
        window.set_default_size (1024, 720);

        // Верхняя панель (HeaderBar)
        var header = new HeaderBar ();
        window.set_titlebar (header);

        // Кнопки навигации (используем стандартные системные иконки)
        var back_btn = new Button.from_icon_name ("go-previous-symbolic");
        var forward_btn = new Button.from_icon_name ("go-next-symbolic");
        var reload_btn = new Button.from_icon_name ("view-refresh-symbolic");

        header.pack_start (back_btn);
        header.pack_start (forward_btn);
        header.pack_start (reload_btn);

        // Адресная строка по центру верхней панели
        var url_bar = new Entry ();
        url_bar.set_hexpand (true);
        url_bar.placeholder_text = "Введите адрес или поисковый запрос...";
        header.set_title_widget (url_bar);

        // Сам движок браузера
        var webview = new WebView ();
        webview.set_vexpand (true);
        webview.set_hexpand (true);

        // Логика при нажатии Enter в адресной строке
        url_bar.activate.connect (() => {
            string url = url_bar.text.strip ();
            if (!url.has_prefix ("http://") && !url.has_prefix ("https://")) {
                // Если есть точка и нет пробелов — считаем это доменом
                if (url.contains (".") && !url.contains (" ")) {
                    url = "https://" + url;
                } else {
                    // Иначе ищем в поисковике
                    url = "https://duckduckgo.com/?q=" + Uri.escape_string (url);
                }
            }
            webview.load_uri (url);
        });

        // Привязываем кнопки к действиям движка
        back_btn.clicked.connect (() => { webview.go_back (); });
        forward_btn.clicked.connect (() => { webview.go_forward (); });
        reload_btn.clicked.connect (() => { webview.reload (); });

        // Обновляем текст в адресной строке и статус кнопок при переходе по ссылкам
        webview.notify["uri"].connect (() => {
            url_bar.text = webview.uri;
            back_btn.sensitive = webview.can_go_back ();
            forward_btn.sensitive = webview.can_go_forward ();
        });

        // Меняем заголовок окна, когда загрузился заголовок сайта
        webview.notify["title"].connect (() => {
            if (webview.title != null && webview.title != "") {
                window.title = webview.title + " — MyDistro Browser";
            }
        });

        window.set_child (webview);

        // Домашняя страница при запуске
        webview.load_uri ("https://duckduckgo.com");
        
        window.present ();
    }

    public static int main (string[] args) {
        var app = new DistroBrowser ();
        return app.run (args);
    }
}
