#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <unistd.h>
int main(void) {
    Display *d=XOpenDisplay(0); if(!d) return 1;
    Window w=XCreateSimpleWindow(d,DefaultRootWindow(d),-1622,506,684,428,0,0,0x303030);
    XClassHint cls={"vela-placement-probe","vela-placement-probe"}; XSetClassHint(d,w,&cls);
    XStoreName(d,w,"Vela floating placement probe");
    XSizeHints hints={0}; hints.flags=PMinSize|PMaxSize;
    hints.min_width=hints.max_width=684; hints.min_height=hints.max_height=428;
    XSetWMNormalHints(d,w,&hints); XMapWindow(d,w); XFlush(d);
    usleep(350000); XMoveWindow(d,w,-1622,506); XFlush(d);
    sleep(4); XDestroyWindow(d,w); XCloseDisplay(d); return 0;
}
