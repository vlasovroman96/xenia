module xf86Globals;
@nogc nothrow:
extern(C): __gshared:

private template HasVersion(string versionId) {
	mixin("version("~versionId~") {enum HasVersion = true;} else {enum HasVersion = false;}");
}

/*
 * Copyright (c) 1997-2003 by The XFree86 Project, Inc.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL
 * THE COPYRIGHT HOLDER(S) OR AUTHOR(S) BE LIABLE FOR ANY CLAIM, DAMAGES OR
 * OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
 * ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 * OTHER DEALINGS IN THE SOFTWARE.
 *
 * Except as contained in this notice, the name of the copyright holder(s)
 * and author(s) shall not be used in advertising or otherwise to promote
 * the sale, use or other dealings in this Software without prior written
 * authorization from the copyright holder(s) and author(s).
 */
/*
 * This file contains all the XFree86 global variables.
 */
import build.xorg_config;
import build.xlibre_server;
import hw.xfree86.common.xf86Helper;
import x11.X;
// import os.os;
// import dix.property;
// import xf86_priv;
import hw.xfree86.parser.xf86Parser;
// import dix.privates;
import hw.xfree86.common.xf86Xinput;
// // import xf86InPriv;
// import xf86Config;
// import include.xf86Xinput;
import hw.xfree86.common.xf86Priv;
import x11.Xosdefs;
import os.os;


/* Globals that video drivers may access */

DevPrivateKeyRec xf86CreateRootWindowKeyRec;
DevPrivateKeyRec xf86ScreenKeyRec;

ScrnInfoPtr* xf86Screens = null;        /* List of ScrnInfos */
ScrnInfoPtr* xf86GPUScreens = null;        /* List of ScrnInfos */

int xf86DRMMasterFd = -1;  /* Command line argument for DRM master file descriptor */

/* Globals that input drivers may access */
InputInfoPtr xf86InputDevs = null;

/* Globals that video drivers may not access */

xf86InfoRec xf86Info;

extern(D)
shared static this() {
    import core.stdc.stdio : fprintf, stderr;
    fprintf(stderr, "!!! GLOBALS STATIC CTOR !!!\n");
    with(xf86Info) {
    consoleFd = -1;
    vtno = -1;
    lastEventTime = -1;
    vtRequestsPending = False;
version(__sun) {
    .vtPendingNum = -1;
}
    dontVTSwitch = False;
    autoVTSwitch = True;
    ShareVTs = False;
    dontZap = False;
    dontZoom = False;
    currentScreen = null;
static if(CSRG_BASED) {
    .consType = -1;
}
    allowMouseOpenFail = False;
    vidModeEnabled = True;
    vidModeAllowNonLocal = False;
    pmFlag = True;
static if(HasVersion!("CONFIG_HAL") || HasVersion!("CONFIG_UDEV") || HasVersion!("CONFIG_WSCONS")) {
    forceInputDevices = False;
    autoAddDevices = True;
    autoEnableDevices = True;
}
else {
    forceInputDevices = True;
    autoAddDevices = False;
    autoEnableDevices = False;
}
// #endif
// static if(CONFIG_UDEV_KMS) {
    autoAddGPU = True;
// }
// else {
//     autoAddGPU = False;
// }
    autoBindGPU = True;
    singleDriver = False;
    }
}

const(char)* xf86ConfigFile = null;
const(char)* xf86ConfigDir = null;
const(char)* xf86ModulePath = DEFAULT_MODULE_PATH;
MessageType xf86ModPathFrom = X_DEFAULT;
const(char)* xf86LogFile = DEFAULT_LOGDIR ~"/"~ DEFAULT_LOGPREFIX;
MessageType xf86LogFileFrom = X_DEFAULT;
Bool xf86LogFileWasOpened = False;
serverLayoutRec xf86ConfigLayout = { null, };
confDRIRec xf86ConfigDRI = { 0, };

XF86ConfigPtr xf86configptr = null;
Bool xf86Resetting = False;
Bool xf86Initialising = False;
Bool xf86DoConfigure = False;
Bool xf86ProbeIgnorePrimary = False;
DriverPtr* xf86DriverList = null;
int xf86NumDrivers = 0;
InputDriverPtr* xf86InputDriverList = null;
int xf86NumInputDrivers = 0;
int xf86NumScreens = 0;
int xf86NumGPUScreens = 0;

const(char)*[6] xf86VisualNames = [
    "StaticGray",
    "GrayScale",
    "StaticColor",
    "PseudoColor",
    "TrueColor",
    "DirectColor"
];

/* Parameters set only from the command line */
Bool xf86fpFlag = False;
Bool xf86bsEnableFlag = False;
Bool xf86bsDisableFlag = False;
Bool xf86silkenMouseDisableFlag = False;
Bool xf86xkbdirFlag = False;

static if (HAVE_ACPI) {
Bool xf86acpiDisableFlag = False;
}
char* xf86LayoutName = null;
char* xf86ScreenName = null;
char* xf86PointerName = null;
char* xf86KeyboardName = null;
int xf86Verbose = 0;
int xf86LogVerbose = 3;
int xf86FbBpp = -1;
int xf86Depth = -1;
rgb xf86Weight = { 0, 0, 0 };

Bool xf86FlipPixels = False;
Gamma xf86Gamma = { 0.0, 0.0, 0.0 };

Bool xf86AllowMouseOpenFail = False;
Bool xf86AutoBindGPUDisabled = False;

static if(XF86VIDMODE){
Bool xf86VidModeDisabled = False;
Bool xf86VidModeAllowNonLocal = False;
}
Bool xorgHWAccess = False;

int xf86GetConsoleFd()
{
    return xf86Info.consoleFd;
}
