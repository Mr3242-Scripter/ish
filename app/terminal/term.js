hterm.defaultStorage = new lib.Storage.Memory();
window.onload = async function() {
    let stage = 'initializing hterm library';
    try {
        await lib.init();
        stage = 'creating hterm terminal';
        window.term = new hterm.Terminal();


        // Use a visible system-appearance fallback until native preferences arrive.
        // TerminalView updates these with the selected iSH palette after load.
        const fallbackForeground = window.matchMedia('(prefers-color-scheme: dark)').matches ? '#ffffff' : '#000000';
        const setPreference = (name, value) => {
            stage = 'setting hterm preference "' + name + '"';
            term.getPrefs().set(name, value);
        };
        setPreference('background-color', 'transparent');
        setPreference('foreground-color', fallbackForeground);
        setPreference('cursor-color', fallbackForeground);
        setPreference('terminal-encoding', 'iso-2022');
        setPreference('enable-resize-status', false);
        setPreference('copy-on-select', false);
        setPreference('enable-clipboard-notice', false);
        setPreference('user-css-text', termCss);
        setPreference('screen-padding-size', 4);
        // Creating and preloading the <audio> element for this sometimes hangs WebKit on iOS 16.
        setPreference('audible-bell-sound', '');
        // Match xterm: on the alternate screen, wheel scrolling sends arrow keys.
        setPreference('scroll-wheel-may-send-arrow-keys', true);

        stage = 'registering terminal-ready callback';
        term.onTerminalReady = () => {
            try {
                onTerminalReady();
            } catch (error) {
                if (window.reportTerminalError)
                    window.reportTerminalError('Terminal initialization failed during onTerminalReady', error);
                else
                    throw error;
            }
        };
        stage = 'decorating terminal';
        term.decorate(document.getElementById('terminal'));
    } catch (error) {
        if (window.reportTerminalError)
            window.reportTerminalError('Terminal initialization failed during ' + stage, error);
        else
            throw error;
    }
};

var termCss = `
x-screen {
    background: transparent !important;
    overflow: hidden !important;
    -webkit-tap-highlight-color: transparent;
}
x-row {
  text-rendering: optimizeLegibility;
  font-variant-ligatures: normal;
}
.uri-node {
  text-decoration: underline;
}
`;

function onTerminalReady() {

// Shorthand for JS -> native IPC
const native = new Proxy({}, {
    get(obj, prop) {
        return (...args) => {
            if (args.length == 0)
                args = null;
            else if (args.length == 1)
                args = args[0];
            webkit.messageHandlers[prop].postMessage(args);
        };
    },
});

// Functions for native -> JS
window.exports = {};

term.io.push();
term.reset();

let oldProps = {};
function syncProp(name, value) {
    if (oldProps[name] !== value)
        native.propUpdate(name, value);
    oldProps[name] = value;
}
let decoder = new TextDecoder();
exports.write = (data) => {
    term.io.writeUTF16(decoder.decode(lib.codec.stringToCodeUnitArray(data)));
    syncProp('applicationCursor', term.keyboard.applicationCursor);
    syncProp('applicationScroll', wantsScrollEvents());
};
term.io.sendString = term.io.onVTKeyStroke = (data) => {
    native.sendInput(data);
};

// hterm size updates native size
term.io.onTerminalResize = () => native.resize();
exports.getSize = () => [term.screenSize.width, term.screenSize.height];

// selection, copying
term.scrollPort_.screen_.contentEditable = false;
term.blur();
term.focus();
exports.copy = () => term.copySelectionToClipboard();

// focus
// This listener blocks blur events that come in because the webview has lost first responder
term.scrollPort_.screen_.addEventListener('blur', (e) => {
    if (e.target.ownerDocument.activeElement == e.target) {
        e.stopPropagation();
    }
}, {capture: true});
term.scrollPort_.screen_.addEventListener('mousedown', (e) => {
    // Taps while there is a selection should be left to the selection view
    if ((document.getSelection().rangeCount != 0) &&
        (!document.getSelection().isCollapsed)) return;
    native.focus();
});
exports.setFocused = (focus) => {
    if (focus)
        term.focus();
    else
        term.blur();
};
term.scrollPort_.screen_.addEventListener('focus', (e) => native.syncFocus());

// scrolling
// Disable hterm builtin touch scrolling
term.scrollPort_.onTouch = (e) => {
    // Convince hterm that we called preventDefault() and that it shouldn't do more handling, but don't actually call it because that would break text selection
    Object.defineProperty(e, 'defaultPrevented', {value: true});
};
// Scroll to bottom wrapper
exports.scrollToBottom = () => term.scrollEnd();
// Set scroll position
exports.newScrollTop = (y) => {
    // two lines instead of one because the value you read out of scrollTop can be different from the value you write into it
    term.scrollPort_.screen_.scrollTop = y;
    lastScrollTop = term.scrollPort_.screen_.scrollTop;
};

// Route wheel gestures to programs that handle their own scrolling.
function wantsScrollEvents() {
    if (term.vt.mouseReport != term.vt.MOUSE_REPORT_DISABLED)
        return true;
    return !!term.scrollWheelArrowKeys_ && term.keyboard.applicationCursor && !term.isPrimaryScreen();
}
let applicationScrollRemainder = 0;
exports.applicationScroll = (deltaY, x, y) => {
    if (deltaY * applicationScrollRemainder < 0)
        applicationScrollRemainder = 0;
    applicationScrollRemainder += deltaY;
    const lineHeight = term.scrollPort_.characterSize.height;
    const lines = Math.trunc(applicationScrollRemainder / lineHeight);
    applicationScrollRemainder -= lines * lineHeight;
    for (let i = 0; i < Math.abs(lines); i++) {
        term.scrollPort_.screen_.dispatchEvent(new WheelEvent('wheel', {
            deltaY: Math.sign(lines),
            deltaMode: WheelEvent.DOM_DELTA_LINE,
            clientX: x,
            clientY: y,
            cancelable: true,
        }));
    }
};

// Send scroll height and position to native code
let lastScrollHeight, lastScrollTop;
function syncScroll() {
    const scrollHeight = parseFloat(term.scrollPort_.scrollArea_.style.height);
    if (scrollHeight != lastScrollHeight)
        native.newScrollHeight(scrollHeight);
    lastScrollHeight = scrollHeight;

    const scrollTop = term.scrollPort_.screen_.scrollTop;
    if (scrollTop != lastScrollTop)
        native.newScrollTop(scrollTop);
    lastScrollTop = scrollTop;
}

const realSyncScrollHeight = hterm.ScrollPort.prototype.syncScrollHeight;
hterm.ScrollPort.prototype.syncScrollHeight = function() {
    realSyncScrollHeight.call(this);
    syncScroll();
};
term.scrollPort_.screen_.addEventListener('scroll', syncScroll);

exports.updateStyle = ({foregroundColor, backgroundColor, fontFamily, fontSize, colorPaletteOverrides = null, blinkCursor, cursorShape}) => {
    term.getPrefs().set('background-color', backgroundColor);
    term.getPrefs().set('foreground-color', foregroundColor);
    term.getPrefs().set('cursor-color', foregroundColor);
    term.getPrefs().set('font-family', fontFamily);
    term.getPrefs().set('font-size', fontSize);
    term.getPrefs().set('color-palette-overrides', colorPaletteOverrides);
    term.getPrefs().set('cursor-blink', blinkCursor);
    term.getPrefs().set('cursor-shape', cursorShape);
};

exports.getCharacterSize = () => {
    return [term.scrollPort_.characterSize.width, term.scrollPort_.characterSize.height];
};

exports.getAllText = () => term.getRowsText(0, term.getRowCount());
exports.clearScrollback = () => term.clearScrollback();
exports.setUserGesture = () => term.accessibilityReader_.hasUserGesture = true;

hterm.openUrl = (url) => native.openLink(url);

native.load();
native.syncFocus();

}
