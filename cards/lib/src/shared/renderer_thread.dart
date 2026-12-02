// Whether the app draws on a thread of its own, away from the one that
// runs the app's code.
//
// Off the web it always does. On the web only the WebAssembly build does,
// and only on a page the browser has isolated (cards.dftr.ly asks for that
// with Document-Isolation-Policy). Safari does not support that header, so
// on an iPhone everything (building, drawing, and capturing an image of a
// page) shares one thread.
export 'renderer_thread_io.dart'
    if (dart.library.js_interop) 'renderer_thread_web.dart';
