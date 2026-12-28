/*
 * Native XFCE4 Panel Plugin for pomodoro-xfce.
 *
 * Security design:
 *  - External isolated plugin (X-XFCE-Internal=false) running under xfce4-panel wrapper.
 *  - Zero shell execution: invokes validated absolute binaries via g_spawn_sync / g_spawn_async
 *    without searching PATH.
 *  - Refuses world-writable binaries or binaries inside world-writable directories.
 *  - Delegates all timer state, validation, alerts, and 0600 atomic storage to the Blood binary.
 */

#define _DEFAULT_SOURCE

#include <gtk/gtk.h>
#include <gio/gio.h>
#include <libxfce4panel/libxfce4panel.h>

#include <limits.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAX_PANEL_OUTPUT_BYTES 65536u
#define MAX_TOOLTIP_LINES 12u

typedef struct {
    XfcePanelPlugin *plugin;
    GtkWidget *button;
    GtkWidget *label;
    GtkWidget *toggle_menu_item;
    GFileMonitor *state_monitor;
    GFileMonitor *config_monitor;
    guint tick_source_id;
    guint idle_refresh_id;
} PomodoroPlugin;

/* Verifies that `path` is an absolute, regular, executable file owned by the current user
 * or root, neither world-writable nor residing in a world-writable directory (e.g. /tmp). */
static bool is_safe_executable(const char *path) {
    if (path == NULL || path[0] != '/') {
        return false;
    }

    char resolved[PATH_MAX];
    if (realpath(path, resolved) == NULL) {
        return false;
    }

    struct stat st;
    if (stat(resolved, &st) != 0) {
        return false;
    }
    if (!S_ISREG(st.st_mode)) {
        return false;
    }
    if (access(resolved, X_OK) != 0) {
        return false;
    }
    if ((st.st_mode & S_IWOTH) != 0) {
        return false;
    }

    uid_t uid = geteuid();
    if (st.st_uid != uid && st.st_uid != 0) {
        return false;
    }

    char *dir = g_path_get_dirname(resolved);
    struct stat pst;
    bool dir_ok = (dir != NULL && stat(dir, &pst) == 0 && (pst.st_mode & S_IWOTH) == 0);
    g_free(dir);
    return dir_ok;
}

/* Resolves `pomodoro-xfce` or `pomodoro-xfce-ui` from trusted fixed locations only. */
static char *resolve_binary(const char *name) {
    const char *home = g_get_home_dir();
    if (home != NULL && home[0] == '/') {
        char *local_bin = g_build_filename(home, ".local", "bin", name, NULL);
        if (is_safe_executable(local_bin)) {
            return local_bin;
        }
        g_free(local_bin);
    }

    static const char *const sys_dirs[] = {
        "/usr/local/bin",
        "/usr/bin",
    };
    for (size_t i = 0; i < G_N_ELEMENTS(sys_dirs); i++) {
        char *cand = g_build_filename(sys_dirs[i], name, NULL);
        if (is_safe_executable(cand)) {
            return cand;
        }
        g_free(cand);
    }

    return NULL;
}

static void pomodoro_refresh(PomodoroPlugin *p);

static void run_cli_action(PomodoroPlugin *p, const char *arg1, const char *arg2) {
    char *bin = resolve_binary("pomodoro-xfce");
    if (bin == NULL) {
        gtk_label_set_text(GTK_LABEL(p->label), "🍅 Missing binary");
        return;
    }

    char *argv[4];
    int idx = 0;
    argv[idx++] = bin;
    argv[idx++] = (char *)arg1;
    if (arg2 != NULL) {
        argv[idx++] = (char *)arg2;
    }
    argv[idx] = NULL;

    gint wait_status = 0;
    (void)g_spawn_sync(
        NULL,
        argv,
        NULL,
        G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
        NULL,
        NULL,
        NULL,
        NULL,
        &wait_status,
        NULL
    );

    g_free(bin);
    pomodoro_refresh(p);
}

static void launch_gui(void) {
    char *ui_bin = resolve_binary("pomodoro-xfce-ui");
    if (ui_bin == NULL) {
        return;
    }

    char *argv[2];
    argv[0] = ui_bin;
    argv[1] = NULL;

    (void)g_spawn_async(
        NULL,
        argv,
        NULL,
        G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
        NULL,
        NULL,
        NULL,
        NULL
    );

    g_free(ui_bin);
}

static void update_toggle_menu_label(PomodoroPlugin *p, const char *status) {
    if (p->toggle_menu_item == NULL || status == NULL) {
        return;
    }
    if (strcmp(status, "Running") == 0) {
        gtk_menu_item_set_label(GTK_MENU_ITEM(p->toggle_menu_item), "Pause");
    } else if (strcmp(status, "Paused") == 0) {
        gtk_menu_item_set_label(GTK_MENU_ITEM(p->toggle_menu_item), "Resume");
    } else {
        gtk_menu_item_set_label(GTK_MENU_ITEM(p->toggle_menu_item), "Start");
    }
}

static void pomodoro_refresh(PomodoroPlugin *p) {
    char *bin = resolve_binary("pomodoro-xfce");
    if (bin == NULL) {
        gtk_label_set_text(GTK_LABEL(p->label), "🍅 Install pomodoro-xfce");
        gtk_widget_set_tooltip_text(p->button, "Could not locate safe pomodoro-xfce binary");
        return;
    }

    char *argv[3];
    argv[0] = bin;
    argv[1] = (char *)"panel";
    argv[2] = NULL;

    char *stdout_buf = NULL;
    gint wait_status = 0;
    gboolean ok = g_spawn_sync(
        NULL,
        argv,
        NULL,
        G_SPAWN_STDERR_TO_DEV_NULL,
        NULL,
        NULL,
        &stdout_buf,
        NULL,
        &wait_status,
        NULL
    );
    g_free(bin);

    if (!ok || stdout_buf == NULL || !g_spawn_check_wait_status(wait_status, NULL)) {
        g_free(stdout_buf);
        gtk_label_set_text(GTK_LABEL(p->label), "🍅 Error");
        return;
    }

    size_t out_len = strlen(stdout_buf);
    if (out_len == 0 || out_len > MAX_PANEL_OUTPUT_BYTES) {
        g_free(stdout_buf);
        gtk_label_set_text(GTK_LABEL(p->label), "🍅 Error");
        return;
    }

    char *status_val = NULL;
    char *markup_val = NULL;
    GString *tooltip = g_string_new(NULL);
    unsigned int tooltip_lines = 0;

    char **lines = g_strsplit(stdout_buf, "\n", 64);
    for (size_t i = 0; lines[i] != NULL; i++) {
        const char *line = lines[i];
        if (g_str_has_prefix(line, "STATUS=") && status_val == NULL) {
            status_val = g_strdup(line + strlen("STATUS="));
        } else if (g_str_has_prefix(line, "MARKUP=") && markup_val == NULL) {
            markup_val = g_strdup(line + strlen("MARKUP="));
        } else if (g_str_has_prefix(line, "TOOLTIP_LINE=") && tooltip_lines < MAX_TOOLTIP_LINES) {
            if (tooltip->len > 0) {
                g_string_append_c(tooltip, '\n');
            }
            g_string_append(tooltip, line + strlen("TOOLTIP_LINE="));
            tooltip_lines++;
        }
    }
    g_strfreev(lines);
    g_free(stdout_buf);

    if (markup_val != NULL && pango_parse_markup(markup_val, -1, 0, NULL, NULL, NULL, NULL)) {
        gtk_label_set_markup(GTK_LABEL(p->label), markup_val);
    } else {
        gtk_label_set_text(GTK_LABEL(p->label), "🍅 25:00");
    }

    if (tooltip->len > 0 && pango_parse_markup(tooltip->str, -1, 0, NULL, NULL, NULL, NULL)) {
        gtk_widget_set_tooltip_markup(p->button, tooltip->str);
    } else {
        gtk_widget_set_tooltip_text(p->button, "Pomodoro Timer");
    }

    update_toggle_menu_label(p, status_val != NULL ? status_val : "Idle");

    g_free(status_val);
    g_free(markup_val);
    g_string_free(tooltip, TRUE);
}

static gboolean on_tick(gpointer user_data) {
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    pomodoro_refresh(p);
    return G_SOURCE_CONTINUE;
}

static gboolean on_idle_refresh(gpointer user_data) {
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    p->idle_refresh_id = 0;
    pomodoro_refresh(p);
    return G_SOURCE_REMOVE;
}

static void on_dir_changed(
    GFileMonitor *monitor,
    GFile *file,
    GFile *other_file,
    GFileMonitorEvent event_type,
    gpointer user_data
) {
    (void)monitor;
    (void)file;
    (void)other_file;
    (void)event_type;

    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    if (p->idle_refresh_id == 0) {
        p->idle_refresh_id = g_idle_add(on_idle_refresh, p);
    }
}

static GFileMonitor *watch_dir_best_effort(const char *dir_path, PomodoroPlugin *p) {
    if (dir_path == NULL || dir_path[0] != '/') {
        return NULL;
    }
    GFile *gf = g_file_new_for_path(dir_path);
    GFileMonitor *mon = g_file_monitor_directory(gf, G_FILE_MONITOR_NONE, NULL, NULL);
    g_object_unref(gf);
    if (mon != NULL) {
        g_signal_connect(mon, "changed", G_CALLBACK(on_dir_changed), p);
    }
    return mon;
}

static void on_button_clicked(GtkButton *btn, gpointer user_data) {
    (void)btn;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    run_cli_action(p, "toggle", NULL);
}

static void on_menu_toggle(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    run_cli_action(p, "toggle", NULL);
}

static void on_menu_open_gui(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    (void)user_data;
    launch_gui();
}

static void on_menu_reset(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    run_cli_action(p, "reset", NULL);
}

static void on_menu_reset_cycle(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    run_cli_action(p, "reset", "--all");
}

static void on_menu_skip(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    run_cli_action(p, "skip", NULL);
}

static void on_menu_exit(GtkMenuItem *item, gpointer user_data) {
    (void)item;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;
    xfce_panel_plugin_remove(p->plugin);
}

static void on_configure_plugin(XfcePanelPlugin *plugin, gpointer user_data) {
    (void)plugin;
    (void)user_data;
    launch_gui();
}

static gboolean on_size_changed(XfcePanelPlugin *plugin, gint size, gpointer user_data) {
    (void)plugin;
    (void)size;
    (void)user_data;
    return TRUE;
}

static void on_free_data(XfcePanelPlugin *plugin, gpointer user_data) {
    (void)plugin;
    PomodoroPlugin *p = (PomodoroPlugin *)user_data;

    if (p->tick_source_id != 0) {
        g_source_remove(p->tick_source_id);
        p->tick_source_id = 0;
    }
    if (p->idle_refresh_id != 0) {
        g_source_remove(p->idle_refresh_id);
        p->idle_refresh_id = 0;
    }
    if (p->state_monitor != NULL) {
        g_file_monitor_cancel(p->state_monitor);
        g_object_unref(p->state_monitor);
        p->state_monitor = NULL;
    }
    if (p->config_monitor != NULL) {
        g_file_monitor_cancel(p->config_monitor);
        g_object_unref(p->config_monitor);
        p->config_monitor = NULL;
    }

    g_free(p);
}

static GtkWidget *append_menu_item(
    XfcePanelPlugin *plugin,
    const char *label,
    GCallback callback,
    PomodoroPlugin *p
) {
    GtkWidget *item = gtk_menu_item_new_with_label(label);
    g_signal_connect(item, "activate", callback, p);
    gtk_widget_show(item);
    xfce_panel_plugin_menu_insert_item(plugin, GTK_MENU_ITEM(item));
    return item;
}

static void pomodoro_construct(XfcePanelPlugin *plugin) {
    PomodoroPlugin *p = g_new0(PomodoroPlugin, 1);
    p->plugin = plugin;

    xfce_panel_plugin_set_small(plugin, FALSE);
    xfce_panel_plugin_menu_show_configure(plugin);

    p->button = gtk_button_new();
    gtk_button_set_relief(GTK_BUTTON(p->button), GTK_RELIEF_NONE);
    gtk_widget_set_can_focus(p->button, FALSE);

    p->label = gtk_label_new("🍅 25:00");
    /* Reserve a stable minimum character width and center text so clicking/ticking never shifts panel layout. */
    gtk_label_set_width_chars(GTK_LABEL(p->label), 12);
    gtk_label_set_xalign(GTK_LABEL(p->label), 0.5f);
    gtk_widget_set_margin_start(p->label, 4);
    gtk_widget_set_margin_end(p->label, 4);

    /* Apply plugin-local CSS only (never screen-wide) for crisp tabular numerals and consistent padding. */
    GtkCssProvider *css = gtk_css_provider_new();
    (void)gtk_css_provider_load_from_data(
        css,
        "button { padding: 0 4px; } label { font-feature-settings: \"tnum\"; }",
        -1,
        NULL
    );
    gtk_style_context_add_provider(
        gtk_widget_get_style_context(p->button),
        GTK_STYLE_PROVIDER(css),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
    );
    gtk_style_context_add_provider(
        gtk_widget_get_style_context(p->label),
        GTK_STYLE_PROVIDER(css),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
    );
    g_object_unref(css);

    gtk_container_add(GTK_CONTAINER(p->button), p->label);

    gtk_container_add(GTK_CONTAINER(plugin), p->button);
    xfce_panel_plugin_add_action_widget(plugin, p->button);

    g_signal_connect(p->button, "clicked", G_CALLBACK(on_button_clicked), p);
    g_signal_connect(plugin, "configure-plugin", G_CALLBACK(on_configure_plugin), NULL);
    g_signal_connect(plugin, "size-changed", G_CALLBACK(on_size_changed), p);
    g_signal_connect(plugin, "free-data", G_CALLBACK(on_free_data), p);

    /* Right-click context menu items */
    p->toggle_menu_item = append_menu_item(plugin, "Start", G_CALLBACK(on_menu_toggle), p);
    (void)append_menu_item(plugin, "Open GUI", G_CALLBACK(on_menu_open_gui), p);
    (void)append_menu_item(plugin, "Reset", G_CALLBACK(on_menu_reset), p);
    (void)append_menu_item(plugin, "Reset Cycle", G_CALLBACK(on_menu_reset_cycle), p);
    (void)append_menu_item(plugin, "Skip Phase", G_CALLBACK(on_menu_skip), p);

    GtkWidget *sep = gtk_separator_menu_item_new();
    gtk_widget_show(sep);
    xfce_panel_plugin_menu_insert_item(plugin, GTK_MENU_ITEM(sep));

    (void)append_menu_item(plugin, "Exit (Remove from Panel)", G_CALLBACK(on_menu_exit), p);

    /* Watch state and config directories for instant sync with GUI & CLI */
    const char *home = g_get_home_dir();
    const char *xdg_state = g_getenv("XDG_STATE_HOME");
    const char *xdg_config = g_getenv("XDG_CONFIG_HOME");

    char *state_dir = (xdg_state != NULL && xdg_state[0] == '/')
        ? g_build_filename(xdg_state, "pomodoro-xfce", NULL)
        : (home != NULL ? g_build_filename(home, ".local", "state", "pomodoro-xfce", NULL) : NULL);
    char *config_dir = (xdg_config != NULL && xdg_config[0] == '/')
        ? g_build_filename(xdg_config, "pomodoro-xfce", NULL)
        : (home != NULL ? g_build_filename(home, ".config", "pomodoro-xfce", NULL) : NULL);

    p->state_monitor = watch_dir_best_effort(state_dir, p);
    p->config_monitor = watch_dir_best_effort(config_dir, p);
    g_free(state_dir);
    g_free(config_dir);

    gtk_widget_show_all(p->button);
    pomodoro_refresh(p);
    p->tick_source_id = g_timeout_add_seconds(1, on_tick, p);
}

XFCE_PANEL_PLUGIN_REGISTER(pomodoro_construct)
