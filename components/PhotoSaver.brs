sub init()
    m.a = m.top.findNode("a")
    m.b = m.top.findNode("b")
    m.clipA = m.top.findNode("clipA")
    m.clipB = m.top.findNode("clipB")
    m.turnA = m.top.findNode("turnA")
    m.turnB = m.top.findNode("turnB")
    m.bgA = m.top.findNode("bgA")
    m.bgB = m.top.findNode("bgB")
    m.backdropA = m.top.findNode("backdropA")
    m.backdropB = m.top.findNode("backdropB")
    m.msg = m.top.findNode("msg")
    m.timer = m.top.findNode("timer")
    m.fade = m.top.findNode("fade")
    m.fadeInterp = m.top.findNode("fadeInterp")

    m.captionGroup = m.top.findNode("captionGroup")
    m.captionBg = m.top.findNode("captionBg")
    m.captionLabel = m.top.findNode("captionLabel")
    m.clockGroup = m.top.findNode("clockGroup")
    m.clockLabel = m.top.findNode("clockLabel")
    m.clockShadow = m.top.findNode("clockShadow")
    m.clockTimer = m.top.findNode("clockTimer")
    m.zoomA = m.top.findNode("zoomA")
    m.zoomAInterp = m.top.findNode("zoomAInterp")
    m.zoomB = m.top.findNode("zoomB")
    m.zoomBInterp = m.top.findNode("zoomBInterp")

    m.photos = []
    m.index = -1
    m.showingB = false
    m.pending = false
    m.photoReady = false
    m.backdropDone = false
    m.nextPhoto = m.b
    m.nextBackdrop = m.bgB
    m.failures = 0
    ' Orientation tag (1 to 8) of the photo on each slide; 1 means upright
    m.orientA = 1
    m.orientB = 1

    ' Options; all extras are off unless switched on in settings
    m.shuffle = true
    m.fill = true
    m.captionMode = "off"
    m.pan = false
    m.clock = false
    m.clockLeft = false
    m.zoomIn = false

    m.timer.observeField("fire", "showNext")
    m.clockTimer.observeField("fire", "updateClock")
    m.a.observeField("loadStatus", "onLoadStatus")
    m.b.observeField("loadStatus", "onLoadStatus")
    m.bgA.observeField("loadStatus", "onLoadStatus")
    m.bgB.observeField("loadStatus", "onLoadStatus")
end sub

sub applyOptions()
    o = m.top.options
    if o = invalid then return
    if o.shuffle <> invalid then m.shuffle = o.shuffle
    if o.fill <> invalid then m.fill = o.fill
    if o.caption <> invalid then m.captionMode = o.caption
    if o.pan <> invalid then m.pan = o.pan
    if o.clock <> invalid then m.clock = o.clock
end sub

sub onPhotos()
    applyOptions()

    if m.shuffle then
        m.photos = shuffle(m.top.photos)
    else
        ' In order: sorted by folder, then file name
        m.photos = m.top.photos
        m.photos.Sort("i")
    end if

    if m.photos.Count() = 0 then
        m.msg.text = "No photos found. Put JPG or PNG files on the USB drive and plug it into the Roku."
        return
    end if
    m.msg.visible = false
    m.backdropA.visible = m.fill
    m.backdropB.visible = m.fill

    if m.clock then
        m.clock24 = (CreateObject("roDeviceInfo").GetClockFormat() = "24h")
        updateClock()
        m.clockGroup.visible = true
        m.clockTimer.control = "start"
    end if

    showNext()
end sub

' Loads the next photo into whichever slide is currently hidden. The slide is
' revealed by tryReveal() once the photo and its backdrop have both loaded.
sub showNext()
    if m.photos.Count() = 0 then return
    m.index = (m.index + 1) mod m.photos.Count()
    uri = m.photos[m.index]

    if m.showingB then
        m.nextPhoto = m.a
        m.nextBackdrop = m.bgA
    else
        m.nextPhoto = m.b
        m.nextBackdrop = m.bgB
    end if

    ' A Poster sends no load event if it is given the photo it already holds
    ' (this happens in albums of one or two photos), so count that as loaded.
    m.photoReady = (m.nextPhoto.uri = uri and m.nextPhoto.loadStatus = "ready")
    m.backdropDone = (not m.fill) or (m.nextBackdrop.uri = uri and m.nextBackdrop.loadStatus = "ready")
    m.pending = true

    orient = readOrientation(uri)
    if m.showingB then m.orientA = orient else m.orientB = orient
    turnBackdrop(m.nextBackdrop, orient)

    if m.fill then m.nextBackdrop.uri = uri
    m.nextPhoto.uri = uri
    tryReveal()
end sub

' Called whenever a photo or backdrop starts, finishes or fails loading.
sub onLoadStatus(event as object)
    if not m.pending then return
    node = event.getRoSGNode()
    status = event.getData()

    if node.isSameNode(m.nextPhoto) then
        if status = "ready" then
            m.photoReady = true
        else if status = "failed" then
            ' Skip unreadable files, but give up if every file fails
            m.failures = m.failures + 1
            if m.failures < m.photos.Count() then
                showNext()
            else
                m.pending = false
                m.msg.text = "The photos on the USB drive could not be displayed."
                m.msg.visible = true
            end if
            return
        end if
    else if node.isSameNode(m.nextBackdrop) then
        ' A backdrop that fails to load is simply left out
        if status = "ready" or status = "failed" then m.backdropDone = true
    end if
    tryReveal()
end sub

' Crossfades to the hidden slide once everything on it has loaded, so the
' backdrop never pops in late. The timer for the next photo starts here, so
' every photo gets its full time on screen however long it took to load.
sub tryReveal()
    if not (m.pending and m.photoReady and m.backdropDone) then return
    m.pending = false
    m.failures = 0
    ' Orientation tag (1 to 8) of the photo on each slide; 1 means upright
    m.orientA = 1
    m.orientB = 1

    isB = m.nextPhoto.isSameNode(m.b)
    layoutPhoto(isB)
    if m.pan then startZoom(isB)
    if isB then
        m.fadeInterp.keyValue = [0.0, 1.0]
    else
        m.fadeInterp.keyValue = [1.0, 0.0]
    end if
    m.showingB = isB
    m.fade.control = "start"
    updateCaption(m.nextPhoto.uri)
    if m.clock then moveClock()
    m.timer.control = "start"
end sub

' ---- Pan and zoom ----

' Sizes and centres the incoming photo so it fits the screen without cropping,
' turns it upright if it is stored sideways or upside down, and sets its
' clipping frame to exactly the rectangle it ends up covering.
sub layoutPhoto(isB as boolean)
    if isB then
        photo = m.b
        clip = m.clipB
        turn = m.turnB
        orient = m.orientB
    else
        photo = m.a
        clip = m.clipA
        turn = m.turnA
        orient = m.orientA
    end if
    sideways = (orient >= 5)

    ' Space the stored picture may fill before it is turned
    maxW = 1920
    maxH = 1080
    if sideways then
        maxW = 1080
        maxH = 1920
    end if

    w = maxW
    h = maxH
    bw = photo.bitmapWidth
    bh = photo.bitmapHeight
    if bw > 0 and bh > 0 then
        ratio = maxW / bw
        if maxH / bh < ratio then ratio = maxH / bh
        w = Int(bw * ratio + 0.5)
        h = Int(bh * ratio + 0.5)
    end if

    photo.scale = [1.0, 1.0]
    photo.width = w
    photo.height = h
    photo.translation = [Int((1920 - w) / 2), Int((1080 - h) / 2)]
    turn.rotation = turnAngle(orient)

    ' On screen, a sideways photo is as wide as it is stored tall
    if sideways then
        shown = w
        w = h
        h = shown
    end if
    clip.clippingRect = [Int((1920 - w) / 2), Int((1080 - h) / 2), w, h]
end sub

' ---- Sideways and upside-down photos ----

' Angle, in the anticlockwise radians SceneGraph uses, that stands a photo
' with the given orientation tag upright. Mirrored photos (rare) are turned
' but not un-mirrored.
function turnAngle(orient as integer) as float
    if orient = 3 or orient = 4 then return 3.14159265
    if orient = 5 or orient = 6 then return -1.57079633
    if orient = 7 or orient = 8 then return 1.57079633
    return 0.0
end function

' Turns the blurred backdrop the same way as its photo
sub turnBackdrop(bg as object, orient as integer)
    if orient >= 5 then
        bg.width = 1080
        bg.height = 1920
        bg.translation = [420, -420]
        bg.scaleRotateCenter = [540, 960]
    else
        bg.width = 1920
        bg.height = 1080
        bg.translation = [0, 0]
        bg.scaleRotateCenter = [960, 540]
    end if
    bg.rotation = turnAngle(orient)
end sub

' Reads the orientation tag (1 to 8) from the start of a JPG. Returns 1,
' meaning upright, for other file types and for photos with no tag.
function readOrientation(uri as string) as integer
    lower = LCase(uri)
    if Right(lower, 4) <> ".jpg" and Right(lower, 5) <> ".jpeg" then return 1

    ' The tag is always near the start, so the whole photo is not needed
    bytes = CreateObject("roByteArray")
    if not bytes.ReadFile(uri, 0, 65536) then
        bytes = CreateObject("roByteArray")
        if not bytes.ReadFile(uri) then return 1
    end if
    n = bytes.Count()
    if n < 4 or bytes[0] <> 255 or bytes[1] <> 216 then return 1

    ' Step through the blocks at the start of the file to the "Exif" block
    pos = 2
    while pos + 10 <= n
        if bytes[pos] <> 255 then return 1
        marker = bytes[pos + 1]
        if marker = 218 or marker = 217 then return 1
        if marker = 225 and bytes[pos + 4] = 69 and bytes[pos + 5] = 120 and bytes[pos + 6] = 105 and bytes[pos + 7] = 102 then
            return exifOrientation(bytes, pos + 10, n)
        end if
        pos = pos + 2 + bytes[pos + 2] * 256 + bytes[pos + 3]
    end while
    return 1
end function

function exifOrientation(bytes as object, start as integer, n as integer) as integer
    if start + 8 > n then return 1
    little = (bytes[start] = 73)
    ifd = start + readNumber(bytes, start + 4, 4, little)
    if ifd < start or ifd + 2 > n then return 1
    count = readNumber(bytes, ifd, 2, little)
    for i = 0 to count - 1
        entry = ifd + 2 + 12 * i
        if entry + 12 > n then return 1
        if readNumber(bytes, entry, 2, little) = 274 then
            value = readNumber(bytes, entry + 8, 2, little)
            if value >= 1 and value <= 8 then return value
            return 1
        end if
    end for
    return 1
end function

function readNumber(bytes as object, at as integer, size as integer, little as boolean) as integer
    value = 0
    for i = 0 to size - 1
        if little then
            value = value * 256 + bytes[at + size - 1 - i]
        else
            value = value * 256 + bytes[at + i]
        end if
    end for
    return value
end function

' Slowly zooms the incoming photo in or out around a random point, which
' reads as a gentle pan. Alternates direction from one photo to the next.
' Only the picture moves; the clipping frame keeps the photo's edges still.
sub startZoom(isB as boolean)
    if isB then
        photo = m.b
        interp = m.zoomBInterp
        anim = m.zoomB
    else
        photo = m.a
        interp = m.zoomAInterp
        anim = m.zoomA
    end if

    ' A point in the middle part of the photo, in the photo's own coordinates
    photo.scaleRotateCenter = [photo.width * (0.3 + Rnd(0) * 0.4), photo.height * (0.3 + Rnd(0) * 0.4)]
    m.zoomIn = not m.zoomIn
    if m.zoomIn then
        interp.keyValue = [[1.0, 1.0], [1.12, 1.12]]
    else
        interp.keyValue = [[1.12, 1.12], [1.0, 1.0]]
    end if
    anim.control = "start"
end sub

' ---- Caption ----

sub updateCaption(uri as string)
    text = ""
    if m.captionMode = "album" then
        text = albumName(uri)
    else if m.captionMode = "file" then
        text = fileName(uri)
    end if

    if text = "" then
        m.captionGroup.visible = false
        return
    end if
    m.captionLabel.text = text
    m.captionBg.width = m.captionLabel.boundingRect().width + 40
    m.captionGroup.visible = true
end sub

' "ext1:/Trips/2025 Italy/IMG_1.jpg" -> ["Trips", "2025 Italy", "IMG_1.jpg"]
function pathParts(uri as string) as object
    idx = Instr(1, uri, ":/")
    if idx > 0 then uri = Mid(uri, idx + 2)
    return uri.Split("/")
end function

' Folder path of the photo, e.g. "Trips / 2025 Italy"; "" for loose photos
function albumName(uri as string) as string
    parts = pathParts(uri)
    name = ""
    for i = 0 to parts.Count() - 2
        if i > 0 then name = name + " / "
        name = name + parts[i]
    end for
    return name
end function

' File name without its extension
function fileName(uri as string) as string
    parts = pathParts(uri)
    if parts.Count() = 0 then return ""
    name = parts[parts.Count() - 1]
    for i = Len(name) to 2 step -1
        if Mid(name, i, 1) = "." then return Left(name, i - 1)
    end for
    return name
end function

' ---- Clock ----

sub updateClock()
    now = CreateObject("roDateTime")
    now.ToLocalTime()
    hours = now.GetHours()
    minutes = Right("0" + now.GetMinutes().ToStr(), 2)
    if m.clock24 then
        text = Right("0" + hours.ToStr(), 2) + ":" + minutes
    else
        suffix = " am"
        if hours >= 12 then suffix = " pm"
        hours = hours mod 12
        if hours = 0 then hours = 12
        text = hours.ToStr() + ":" + minutes + suffix
    end if
    m.clockLabel.text = text
    m.clockShadow.text = text
end sub

' Swaps the clock between the top corners on each photo change
sub moveClock()
    m.clockLeft = not m.clockLeft
    if m.clockLeft then
        m.clockGroup.translation = [60, 50]
    else
        m.clockGroup.translation = [1580, 50]
    end if
end sub

function shuffle(list as object) as object
    out = []
    for each item in list
        out.Push(item)
    end for
    for i = out.Count() - 1 to 1 step -1
        j = Rnd(i + 1) - 1
        tmp = out[i]
        out[i] = out[j]
        out[j] = tmp
    end for
    return out
end function
