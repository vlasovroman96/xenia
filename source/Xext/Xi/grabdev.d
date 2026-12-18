module Xi.grabdev;
@nogc nothrow:
extern(C): __gshared:
/************************************************************

Copyright 1989, 1998  The Open Group

Permission to use, copy, modify, distribute, and sell this software and its
documentation for any purpose is hereby granted without fee, provided that
the above copyright notice appear in all copies and that both that
copyright notice and this permission notice appear in supporting
documentation.

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
OPEN GROUP BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN
AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Except as contained in this notice, the name of The Open Group shall not be
used in advertising or otherwise to promote the sale, use or other dealings
in this Software without prior written authorization from The Open Group.

Copyright 1989 by Hewlett-Packard Company, Palo Alto, California.

			All Rights Reserved

Permission to use, copy, modify, and distribute this software and its
documentation for any purpose and without fee is hereby granted,
provided that the above copyright notice appear in all copies and that
both that copyright notice and this permission notice appear in
supporting documentation, and that the name of Hewlett-Packard not be
used in advertising or publicity pertaining to distribution of the
software without specific, written prior permission.

HEWLETT-PACKARD DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE, INCLUDING
ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS, IN NO EVENT SHALL
HEWLETT-PACKARD BE LIABLE FOR ANY SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR
ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS
SOFTWARE.

********************************************************/

/***********************************************************************
 *
 * Extension function to grab an extension device.
 *
 */

import build.dix_config;

import externs.X11.extensions.XI;
// //import externs.X11.extensions.XIproto;

import dix.dix_priv;
import dix.request_priv;
import Xi.handlers;

import dix.inputstr;           /* DeviceIntPtr      */
import dix.window;          /* window structure  */
public import Xi.exglobals;
public import Xi.extinit;

import Xi.grabdev;
import externs.X11.extensions.XIproto;
import externs.X11.extensions.XI;
import dix.dixutils;
import dix.devices;
import dix.events;
import common.swap;


// XExtEventInfo[1] EventInfo;
// int ExtEventIndex;

/***********************************************************************
 *
 * Grab an extension device.
 *
 */

int ProcXGrabDevice(ClientPtr client)
{
    mixin(X_REQUEST_HEAD_AT_LEAST!xGrabDeviceReq);
    XRequestFieldCard32(client, &stuff.grabWindow);
    XRequestFieldCard32(client, &stuff.time);
    XRequestFieldCard16(client, &stuff.event_count);
    mixin(X_REQUEST_REST_COUNT_CARD32!("stuff.event_count"));

    int rc = void;
    DeviceIntPtr dev = void;
    GrabMask mask = void;
    tmask[EMASKSIZE] tmp = void;

    xGrabDeviceReply reply = {
        RepType: X_GrabDevice,
    };

    rc = dixLookupDevice(&dev, stuff.deviceid, client, DixGrabAccess);
    if (rc != Success)
        return rc;

    if ((rc = CreateMaskFromList(client, cast(XEventClass*) &stuff[1],
                                 stuff.event_count, tmp.ptr, dev,
                                 X_GrabDevice)) != Success)
        return rc;

    mask.xi = tmp[stuff.deviceid].mask;

    rc = GrabDevice(client, dev, stuff.other_devices_mode,
                    stuff.this_device_mode, stuff.grabWindow,
                    stuff.ownerEvents, stuff.time,
                    &mask, XI, None, None, &reply.status);

    if (rc != Success)
        return rc;

    return mixin(X_SEND_REPLY_SIMPLE!("client", "reply"));
}

/***********************************************************************
 *
 * This procedure creates an event mask from a list of XEventClasses.
 *
 * Procedure is as follows:
 * An XEventClass is (deviceid << 8 | eventtype). For each entry in the list,
 * get the device. Then run through all available event indices (those are
 * set when XI starts up) and binary OR's the device's mask to whatever the
 * event mask for the given event type was.
 * If an error occurs, it is sent to the client. Errors are generated if
 *  - if the device given in the event class is invalid
 *  - if the device in the class list is not the device given as parameter (no
 *  error if parameter is NULL)
 *
 * mask has to be size EMASKSIZE and pre-allocated.
 *
 * @param client The client to send the error to (if one occurs)
 * @param list List of event classes as sent from the client.
 * @param count Number of elements in list.
 * @param mask Preallocated mask (size EMASKSIZE).
 * @param dev The device we're creating masks for.
 * @param req The request we're processing. Used to fill in error fields.
 */

int CreateMaskFromList(ClientPtr client, XEventClass* list, int count, tmask* mask, DeviceIntPtr dev, int req)
{
    int rc = void, i = void, j = void;
    int device = void;
    DeviceIntPtr tdev = void;

    memset(mask, 0, EMASKSIZE * tmask.sizeof);

    for (i = 0; i < count; i++, list++) {
        device = cast(int)(*list >> 8);
        if (device > 255)
            return BadClass;

        rc = dixLookupDevice(&tdev, device, client, DixUseAccess);
        if (rc != BadDevice && rc != Success)
            return rc;
        if (rc == BadDevice || (dev !is null && tdev != dev))
            return BadClass;

        for (j = 0; j < ExtEventIndex; j++)
            if (EventInfo[j].type == (*list & 0xff)) {
                mask[device].mask |= EventInfo[j].mask;
                mask[device].dev = cast(void*) tdev;
                break;
            }
    }
    return Success;
}
