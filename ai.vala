using Gtk;
using WebKit;

public class DistroBrowser : Gtk.Application {
    private ApplicationWindow window;
    private Notebook notebook;
    private Entry url_bar;
    private Button back_btn;
    private Button forward_btn;
    
    // Единая сессия и настройки для всех вкладок (экономит ОЗУ)
    private NetworkSession network_session;
    private WebKit.Settings web_settings;
    private WebContext web_context;

    public DistroBrowser () {
        Object (
            application_id: "org.mydistro.browser",
            flags: ApplicationFlags.DEFAULT_FLAGS
        );
    }

    protected override void activate () {
        // 1. Включаем темную тему GTK и загружаем наш кастомный CSS
        var gtk_settings = Gtk.Settings.get_default ();
        if (gtk_settings != null) {
            gtk_settings.gtk_application_prefer_dark_theme = true;
        }
        apply_custom_css ();

        // 2. Настраиваем сохранение куки, сессий и кэша на диск
        string data_dir = Path.build_filename (Environment.get_user_data_dir (), "mybrowser");
        string cache_dir = Path.build_filename (Environment.get_user_cache_dir (), "mybrowser");
        network_session = new NetworkSession (data_dir, cache_dir);

        var cookie_mgr = network_session.get_cookie_manager ();
        cookie_mgr.set_persistent_storage (
            Path.build_filename (data_dir, "cookies.sqlite"),
            CookiePersistentStorage.SQLITE
        );
        cookie_mgr.set_accept_policy (CookieAcceptPolicy.NO_THIRD_PARTY); // Блокируем сторонние трекеры

        // 3. Максимальная оптимизация памяти (RAM)
        web_context = WebContext.get_default ();
        // DOCUMENT_VIEWER заставляет движок держать минимум кэша в оперативке
        web_context.set_cache_model (CacheModel.DOCUMENT_VIEWER);

        web_settings = new WebKit.Settings ();
        web_settings.enable_page_cache = false; // Не хранить старые страницы в ОЗУ
        web_settings.enable_BackForwardNavigationGestures = false;
        web_settings.enable_developer_extras = false; // Отключаем инспектор для экономии памяти
        web_settings.enable_smooth_scrolling = true;

        // 4. Создаем главное окно
        window = new ApplicationWindow (this);
        window.title = "MyDistro Browser";
        window.set_default_size (1100, 750);

        // Верхняя панель
        var header = new HeaderBar ();
        window.set_titlebar (header);

        back_btn = new Button.from_icon_name ("go-previous-symbolic");
        forward_btn = new Button.from_icon_name ("go-next-symbolic");
        var reload_btn = new Button.from_icon_name ("view-refresh-symbolic");
        var new_tab_btn = new Button.from_icon_name ("tab-new-symbolic");

        header.pack_start (back_btn);
        header.pack_start (forward_btn);
        header.pack_start (reload_btn);
        header.pack_end (new_tab_btn);

        // Адресная строка
        url_bar = new Entry ();
        url_bar.set_hexpand (true);
        url_bar.placeholder_text = "Поиск или адрес сайта (Ctrl+L)...";
        header.set_title_widget (url_bar);

        // Панель вкладок (Notebook)
        notebook = new Notebook ();
        notebook.scrollable = true;
        notebook.show_border = false;

        // При переключении вкладки обновляем адресную строку и заголовок
        notebook.switch_page.connect ((page, page_num) => {
            var view = page as WebView;
            if (view != null) {
                update_ui_for_webview (view);
            }
        });

        // События кнопок и адресной строки
        url_bar.activate.connect (() => {
            var view = get_current_webview ();
            if (view != null) {
                load_input_url (view, url_bar.text);
                view.grab_focus (); // Возвращаем фокус на сайт
            }
        });

        back_btn.clicked.connect (() => {
            var view = get_current_webview ();
            if (view != null) view.go_back ();
        });

        forward_btn.clicked.connect (() => {
            var view = get_current_webview ();
            if (view != null) view.go_forward ();
        });

        reload_btn.clicked.connect (() => {
            var view = get_current_webview ();
            if (view != null) view.reload ();
        });

        new_tab_btn.clicked.connect (() => {
            create_tab ("https://duckduckgo.com");
        });

        // 5. Подключаем горячие клавиши (Хоткеи)
        setup_shortcuts ();

        window.set_child (notebook);

        // Открываем первую вкладку при старте
        create_tab ("https://duckduckgo.com");

        window.present ();
    }

    private void create_tab (string initial_url) {
        // Создаем WebView с нашей общей сессией и облегченными настройками
        var webview = new WebView () {
            network_session = network_session,
            settings = web_settings,
            vexpand = true,
            hexpand = true
        };

        // Заливаем фон темным цветом (#18181b), чтобы не было белых вспышек при загрузке
        Gdk.RGBA dark_bg = { 0.094f, 0.094f, 0.105f, 1.0f };
        webview.set_background_color (dark_bg);

        // Виджет заголовка вкладки (Текст + Кнопка закрытия)
        var tab_box = new Box (Orientation.HORIZONTAL, 6);
        var tab_label = new Label ("Новая вкладка");
        tab_label.ellipsize = Pango.EllipsizeMode.END;
        tab_label.width_chars = 16;
        tab_label.max_width_chars = 20;

        var close_btn = new Button.from_icon_name ("window-close-symbolic");
        close_btn.add_css_class ("flat");
        close_btn.add_css_class ("tab-close-btn");

        tab_box.append (tab_label);
        tab_box.append (close_btn);

        int page_idx = notebook.append_page (webview, tab_box);
        notebook.set_tab_reorderable (webview, true); // Вкладки можно перетаскивать мышкой
        notebook.set_current_page (page_idx);

        // Закрытие вкладки по клику на крестик
        close_btn.clicked.connect (() => {
            close_tab (webview);
        });

        // Следим за изменением URL
        webview.notify["uri"].connect (() => {
            if (webview == get_current_webview ()) {
                update_ui_for_webview (webview);
            }
        });

        // Следим за изменением заголовка сайта
        webview.notify["title"].connect (() => {
            if (webview.title != null && webview.title != "") {
                tab_label.label = webview.title;
            }
            if (webview == get_current_webview ()) {
                update_ui_for_webview (webview);
            }
        });

        // Если сайт просит открыть ссылку в новой вкладке (target="_blank")
        webview.create.connect ((navigation_action) => {
            var req = navigation_action.get_request ();
            create_tab (req.get_uri ());
            return null;
        });

        webview.load_uri (initial_url);
    }

    private void close_tab (WebView webview) {
        int page_num = notebook.page_num (webview);
        if (page_num != -1) {
            notebook.remove_page (page_num);
            webview.try_close (); // Освобождаем память движка
        }
        // Если закрыли последнюю вкладку — закрываем браузер
        if (notebook.get_n_pages () == 0) {
            window.close ();
        }
    }

    private WebView? get_current_webview () {
        int idx = notebook.get_current_page ();
        if (idx == -1) return null;
        return notebook.get_nth_page (idx) as WebView;
    }

    private void update_ui_for_webview (WebView view) {
        url_bar.text = view.uri ?? "";
        back_btn.sensitive = view.can_go_back ();
        forward_btn.sensitive = view.can_go_forward ();
        if (view.title != null && view.title != "") {
            window.title = view.title + " — MyDistro Browser";
        } else {
            window.title = "MyDistro Browser";
        }
    }

    private void load_input_url (WebView view, string input) {
        string url = input.strip ();
        if (!url.has_prefix ("http://") && !url.has_prefix ("https://")) {
            if (url.contains (".") && !url.contains (" ")) {
                url = "https://" + url;
            } else {
                url = "https://duckduckgo.com/?q=" + Uri.escape_string (url);
            }
        }
        view.load_uri (url);
    }

    private void setup_shortcuts () {
        // Создаем действия для хоткеев
        var action_new_tab = new SimpleAction ("new-tab", null);
        action_new_tab.activate.connect (() => {
            create_tab ("https://duckduckgo.com");
            url_bar.grab_focus ();
        });
        this.add_action (action_new_tab);
        this.set_accels_for_action ("app.new-tab", {"<Control>t"});

        var action_close_tab = new SimpleAction ("close-tab", null);
        action_close_tab.activate.connect (() => {
            var view = get_current_webview ();
            if (view != null) close_tab (view);
        });
        this.add_action (action_close_tab);
        this.set_accels_for_action ("app.close-tab", {"<Control>w"});

        var action_focus_url = new SimpleAction ("focus-url", null);
        action_focus_url.activate.connect (() => {
            url_bar.grab_focus ();
            url_bar.select_region (0, -1);
        });
        this.add_action (action_focus_url);
        this.set_accels_for_action ("app.focus-url", {"<Control>l"});

        var action_reload = new SimpleAction ("reload", null);
        action_reload.activate.connect (() => {
            var view = get_current_webview ();
            if (view != null) view.reload ();
        });
        this.add_action (action_reload);
        this.set_accels_for_action ("app.reload", {"<Control>r", "F5"});
    }

    private void apply_custom_css () {
        var provider = new CssProvider ();
        string css = """
            window, headerbar {
                background-color: #18181b;
                color: #e4e4e7;
                border: none;
                box-shadow: none;
            }
            headerbar {
                min-height: 38px;
                padding: 2px 6px;
                border-bottom: 1px solid #27272a;
            }
            entry {
                background-color: #27272a;
                color: #f4f4f5;
                border: 1px solid #3f3f46;
                border-radius: 6px;
                min-height: 28px;
                padding: 0 10px;
            }
            entry:focus-within {
                border-color: #6366f1;
                background-color: #1e1e24;
            }
            notebook > header {
                background-color: #121215;
                border-bottom: 1px solid #27272a;
            }
            notebook > header > tabs > tab {
                background-color: #18181b;
                color: #a1a1aa;
                padding: 4px 10px;
                border-right: 1px solid #27272a;
                min-height: 26px;
            }
            notebook > header > tabs > tab:checked {
                background-color: #27272a;
                color: #ffffff;
                border-bottom: 2px solid #6366f1;
            }
            .tab-close-btn {
                min-height: 18px;
                min-width: 18px;
                padding: 0px;
                margin: 0px;
                border-radius: 4px;
            }
            .tab-close-btn:hover {
                background-color: #ef4444;
                color: #ffffff;
            }
        """;
        provider.load_from_string (css);
        StyleContext.add_provider_for_display (
            Gdk.Display.get_default (),
            provider,
            STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }

    public static int main (string[] args) {
        var app = new DistroBrowser ();
        return app.run (args);
    }
}
