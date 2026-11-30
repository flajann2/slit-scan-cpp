// application.h of Slit Scan
#pragma once

#include <giomm/resource.h>
#include <gio/gio.h>

using namespace std;

class SlitScanApp : public Gtk::Application {
public:
  // NON_UNIQUE: every launch is an application of its own.
  //
  // Without it there can only be one SlitScan per login session:
  // a second one finds the first over D-Bus, asks it to come to
  // the front, and exits at once with no window and no message.
  // That is a fine thing in a mail program. Here it means that one
  // copy left running out of sight, or stuck, silently stops every
  // later launch from starting.
  // The ID must match the desktop file's name (data/), or desktops
  // cannot tell which icon and name the window belongs to.
  SlitScanApp(std::string appname = "de.atomlogik.SlitScan")
    : Gtk::Application(appname, Gio::Application::Flags::NON_UNIQUE) {
    // Every window of ours -- dialogs and the splash screen as well
    // as the main window -- tells the desktop which application it
    // belongs to. GTK takes that from the application for windows
    // registered with it, and from the program's name for the rest,
    // so the program's name is made the application ID too.
    Glib::set_prgname(appname);
  }

  // ---- What the command line asked for (see main.cpp). Set
  // before run(), which is then given no arguments of its own.

  void set_show_splash(bool show) { show_splash = show; }

  // a setup to open once the window is up; see GelSelection::open()
  void set_setup_to_open(std::string pathname) { setup_to_open = std::move(pathname); }

  // Made the first time it is asked for, and not before: gtkmm's
  // Application starts GTK as it is made, and GTK cannot start
  // without a display. Made at program start, as it once was, it
  // ended every run on a machine with no display -- a render, or
  // just --help -- before main() was even reached.
  static SlitScanApp& get_ss_app() {
    static SlitScanApp ss_app;
    return ss_app;
  }

  friend int main(int argc, char* argv[]);
  
protected:
  
  // Override the startup method to create the window and ball
  virtual void on_startup() override {
    Gtk::Application::on_startup();
    
    main_builder = Gui::obtain_builder();
    main_window = main_builder->get_object<Gtk::Window>(ss::main_window); 
    add_window(*main_window); // before it is shown, so that it is shown as ours
    main_window->show();

    // functionality
    gel_selection = Gui::GelSelection::create();

    // and, unless told otherwise, the splash screen over it all
    if (show_splash) {
      splash = make_unique<Gui::Splash>();
      splash->show();
    }

    // A setup from the command line is opened once the main loop
    // is running, so that anything it has to tell the user has a
    // window to be shown over.
    if (!setup_to_open.empty())
      Glib::signal_idle().connect_once([this] { gel_selection->open(setup_to_open); });
  }

private:
  shared_ptr<Gtk::Builder> main_builder;
  shared_ptr<Gtk::Window> main_window;

  unique_ptr<Gui::GelSelection> gel_selection;
  unique_ptr<Gui::Splash> splash;
  bool show_splash = true;
  std::string setup_to_open;

};

using SSA = class SlitScanApp;
