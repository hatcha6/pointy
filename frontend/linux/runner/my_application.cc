#include "my_application.h"

#include <epoxy/gl.h>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

// What the window is called in the title bar and the task list: the app's
// own name, the same string android:label carries, not the binary name the
// Flutter template puts here.
static constexpr const char* kWindowTitle = "دفتر";

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Reads one GL string from the current context, or "" when the driver has none.
static const gchar* gl_string(GLenum name) {
  const GLubyte* value = glGetString(name);
  return value != nullptr ? reinterpret_cast<const gchar*>(value) : "";
}

// Whether the GPU can run Flutter's OpenGL compositor. It blits and binds
// vertex arrays unconditionally, which need desktop GL 3.0 or GLES 3.0; on
// older GPUs (Intel Ironlake and earlier: GL 2.1) libepoxy aborts the process
// before the first frame, with Impeller and Skia alike.
//
// What it finds is also published as POINTY_GL_* for the app's telemetry:
// without it, a field export cannot tell a till drawing on the CPU from one
// drawing on a weak GPU.
static gboolean gpu_runs_opengl_compositor(GtkWindow* window) {
  gtk_widget_realize(GTK_WIDGET(window));
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkGLContext) context = gdk_window_create_gl_context(
      gtk_widget_get_window(GTK_WIDGET(window)), &error);
  if (context == nullptr || !gdk_gl_context_realize(context, &error)) {
    g_warning("No usable OpenGL context: %s",
              error != nullptr ? error->message : "unknown");
    g_setenv("POINTY_GL_VERSION", "none", TRUE);
    return FALSE;
  }
  int major = 0, minor = 0;
  gdk_gl_context_get_version(context, &major, &minor);
  g_autofree gchar* version = g_strdup_printf("%d.%d", major, minor);
  g_setenv("POINTY_GL_VERSION", version, TRUE);
  // glGetString exists since GL 1.0, so this is safe on the GPUs the probe
  // turns away. The context is released again before Flutter makes its own.
  gdk_gl_context_make_current(context);
  g_setenv("POINTY_GL_RENDERER", gl_string(GL_RENDERER), TRUE);
  g_setenv("POINTY_GL_VENDOR", gl_string(GL_VENDOR), TRUE);
  gdk_gl_context_clear_current();
  return major >= 3;
}

// Picks how Flutter draws. The OpenGL compositor with Impeller is the default
// on any GPU that can run it; on one that cannot, the CPU draws with Skia
// (Impeller has no software path) so the till still opens instead of
// crashing. An explicit FLUTTER_LINUX_RENDERER is respected either way.
//
// The outcome is published as POINTY_RENDERER (impeller | software) and
// POINTY_RENDERER_REASON (gpu | old_gpu | env) for the app's telemetry.
static void choose_renderer(GtkWindow* window, FlDartProject* project) {
  const gchar* renderer = g_getenv("FLUTTER_LINUX_RENDERER");
  const gchar* reason = "env";
  if (renderer == nullptr) {
    if (gpu_runs_opengl_compositor(window)) {
      reason = "gpu";
    } else {
      g_warning("GPU lacks OpenGL 3.0; drawing in software.");
      g_setenv("FLUTTER_LINUX_RENDERER", "software", TRUE);
      renderer = "software";
      reason = "old_gpu";
    }
  }
  const gboolean software = g_strcmp0(renderer, "software") == 0;
  if (software) {
    fl_dart_project_set_enable_impeller(project, FALSE);
  }
  g_setenv("POINTY_RENDERER", software ? "software" : "impeller", TRUE);
  g_setenv("POINTY_RENDERER_REASON", reason, TRUE);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Draw the app's own icon in the task list, the alt-tab switcher and the
  // window's own decorations. GTK resolves the name through the icon theme,
  // which the .deb populates (/usr/share/icons/hicolor/*/apps/ly.daftr.png);
  // run from the portable tarball there is nothing to find and the window is
  // drawn exactly as it was before.
  gtk_window_set_default_icon_name(APPLICATION_ID);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, kWindowTitle);
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, kWindowTitle);
  }

  // Always open maximized; the default size is only what un-maximizing
  // returns to. Asked before the window is shown, it appears maximized.
  gtk_window_set_default_size(window, 1280, 720);
  gtk_window_maximize(window);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);
  // Impeller renders (the Linux default since Flutter 3.47). Release builds
  // ignore the FLUTTER_ENGINE_SWITCH_* environment, so going back to Skia
  // takes a build with fl_dart_project_set_enable_impeller(project, FALSE).
  // FLUTTER_LINUX_RENDERER is read by the GTK embedder, not the engine, so it
  // does work in release.
  choose_renderer(window, project);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
