import Foundation
import LatitudeKit

/// Everything about the app and its maker that Settings, the review prompt and the support pages show, in one place.
/// Values the owner has not given yet are nil or empty, and whatever shows them stays hidden until they are filled in.
enum AppInfo {
    static let name = "Film-Prograph"
    /// The App Store id (the digits in the app's apps.apple.com link): the Rate row opens its write-a-review page. Nil until published.
    static let appStoreID: String? = "6843756874"
    /// Where support mail goes; nil hides the "Email support" row.
    static let supportEmail: String? = "badrinathgovindan2026@gmail.com"
    /// The maker's name, as the App Store shows it.
    static let developer = "Badrinath G"
    /// A web page for the privacy policy and one for support, once hosted; nil keeps them in the app only.
    static let privacyURL = URL(string: "https://badrinith.github.io/latitude-cam-ios/privacy.html")
    static let supportURL = URL(string: "https://badrinith.github.io/latitude-cam-ios/support.html")

    struct OtherApp: Identifiable, Sendable {
        let name: String, blurb: String, symbol: Mark
        let url: URL                                        // its apps.apple.com page
        var id: String { name }
    }
    /// The owner's other apps, for "More apps"; empty hides the row.
    static let otherApps: [OtherApp] = [
        OtherApp(name: "Kidooks", blurb: "Bedtime stories that come alive as picture books.", symbol: .book,
                 url: URL(string: "https://apps.apple.com/app/id6829489694")!),
        OtherApp(name: "KidDrop", blurb: "Days out with the kids, found in one place.", symbol: .balloon,
                 url: URL(string: "https://apps.apple.com/app/id6790133756")!),
        OtherApp(name: "ParkGlas", blurb: "Somewhere to park in Ireland, on a map.", symbol: .pin,
                 url: URL(string: "https://apps.apple.com/app/id6834864910")!),
        OtherApp(name: "Lucarne", blurb: "A new painted wallpaper, every day.", symbol: .window,
                 url: URL(string: "https://apps.apple.com/app/id6831792769")!),
    ]
    /// The maker's App Store page, for "See all apps".
    static let developerPage = URL(string: "https://apps.apple.com/developer/id6790133758")!

    struct Section: Identifiable, Sendable {
        let title: String, body: String
        var id: String { title }
    }
    /// The privacy policy, shown in Settings. Written in docs/privacy.md too, for hosting.
    static let privacy: [Section] = [
        Section(title: "In short",
                body: "Film-Prograph has no account, no ads, no analytics and no tracking, and it doesn't connect to the internet. Your photographs, rolls and recipes stay on your iPhone and in Apple Photos. We never see them.\n\nNothing leaves your iPhone unless you send it yourself, for example by exporting a photo or sharing a recipe."),
        Section(title: "What Film-Prograph uses",
                body: "• The camera, to show the viewfinder and take photographs. Film-Prograph doesn't use the microphone and doesn't record sound or video.\n• Your Photos library, to add each photograph to an album called Film-Prograph and to update that photo when you edit it in Film-Prograph. Film-Prograph asks for full access because it reads its own photographs back, to check they are still there and to update them after an edit. It doesn't browse, read, upload or change your other photos. Limited access works too.\n• Haptics, for the clicks you feel when you turn the dial. Turn them off in Settings › Haptics and sound.\n\nLatitude never asks for your location, so your photographs carry no GPS position."),
        Section(title: "What stays on your iPhone",
                body: "Film-Prograph keeps these in its own storage on your iPhone:\n• Negatives: the RAW (DNG) or processed file of each shot, with its film, your edits and the details the camera records: date, time and time zone, shutter speed, ISO, aperture, focal length, lens and iPhone model.\n• Your rolls and your saved recipes.\n• Developed previews. iOS may clear these when space runs low, and Film-Prograph makes them again from the negatives.\n• Your settings, such as the dial side and the file format.\n\nNone of this is sent to us or to anyone else. Like the data of any app, it is included in your iPhone backups (iCloud Backup or a computer) if you make them. Photographs added to Photos are synced by iCloud Photos if you have turned it on. Backups and iCloud are run by Apple, under Apple's privacy policy."),
        Section(title: "What leaves your iPhone, and only when you choose",
                body: "• Export and Share recipe open the iOS share sheet, and the files go wherever you send them. Exported photographs carry the capture details listed above and \"Film-Prograph\" as the software. They carry no location. A recipe file holds only film and edit settings: no picture and nothing about you.\n• Email support opens your mail app with a message you write. We get only what you send.\n• Rate Film-Prograph opens Film-Prograph's page in the App Store.\n• Support on the web and Read it on the web open our web pages in Safari. They are hosted by GitHub Pages, which, like any web host, sees your IP address when you visit."),
        Section(title: "What we collect",
                body: "Nothing. Film-Prograph contains no analytics, crash-reporting, advertising or tracking code, and no third-party code that collects data. We don't sell or share data, because we don't have any.\n\nApple may pass us anonymous crash reports and usage figures if you have chosen to share analytics with app developers in iPhone Settings › Privacy & Security › Analytics & Improvements. You can turn that off there. The App Store also gives developers overall figures, such as numbers of downloads, that don't identify you."),
        Section(title: "Permissions, and how to change them",
                body: "Film-Prograph asks for the camera and for Photos the first time it needs them. Change either at any time in iPhone Settings › Apps › Film-Prograph. Settings › About in Film-Prograph shows whether each is allowed and opens iPhone Settings for you.\n\nWithout the camera, Film-Prograph can't take photographs. Without Photos, Film-Prograph still keeps every shot in its own rolls, but nothing is added to Photos."),
        Section(title: "Deleting your data",
                body: "• One frame: open it and tap Delete. If it is in Photos, the photo there stays.\n• A roll: Settings › Storage › Delete RAWs. Film-Prograph tells you first if any of its frames are not in Photos, because those will be gone for good.\n• Everything: delete the app. That removes everything Film-Prograph keeps. Photographs already in Photos stay; delete them in Photos, in the Film-Prograph album.\n\nWe hold none of your data, so there is nothing for us to delete or hand over. If you email us, we keep your message only as long as we need it to help you, and delete it whenever you ask."),
        Section(title: "Children",
                body: "Film-Prograph collects no personal information from anyone, children included."),
        Section(title: "Changes to this policy",
                body: "If this policy changes, we will update it here and change the date at the top. If Film-Prograph ever starts collecting any data, this policy will say so before it does, and Film-Prograph will ask you where the law requires it."),
        Section(title: "Contact",
                body: "Use Email support in Settings › Support, or write to badrinathgovindan2026@gmail.com. Your mail app opens with a new message, and we only get what you choose to send."),
    ]
    /// Support's sentence on what the films are: it says so once any stock is modelled on its real film.
    static func filmStyle(_ stocks: [FilmStock]) -> String {
        stocks.contains(where: \.isModelled) ? "Most films are in the style of classic stocks; a few are modelled on the real film and named for it."
            : "The films are in the style of classic stocks, not exact copies."
    }

    /// Support: questions and answers, shown in Settings. Written in docs/support.md too.
    static let support: [Section] = [
        Section(title: "Changing film",
                body: "Tap the film cartridge under the picture and slide through the films: the picture shows each one. Leave it on the one you want and it is loaded. \(filmStyle(FilmStock.all))\n\nPartway through a roll, a new film starts a new roll; the roll you were on keeps its film. To change the look of frames you have already taken, open the roll and tap Develop roll, or open one frame and tap Edit."),
        Section(title: "The controls on the film’s edge",
                body: "Each hole in the film under the picture is a control. Tap one to open its scale and slide; or hold it and slide to change it at once. Pull the film sideways for the next ones, or up to see them all: timer, bracket, format, resolution, histogram, live data, grid, peaking and more. Settings is there too.\n\nRed means you set it. The A at the end of a scale gives it back to the camera. The round A key leaves everything to the camera and closes the film's edge; tap it again and your settings come back.\n\nTo focus, tap the picture; slide across it for lighter or darker. To focus by hand, open Focus and slide; what is sharp is edged in red. Peaking keeps those edges on all the time, and Clipping keeps the stripes on what is too bright. The next tap on the picture is automatic again. Where a lens can't change something, such as a fixed aperture, Film-Prograph says so.\n\nOn an iPhone with Camera Control, slide on the button for zoom, exposure, film and the control you used last. Choose other controls in Settings, Camera Control. To open Film-Prograph with the button, even from a locked iPhone, choose it in the iPhone's Settings, Camera, Camera Control. Photos taken while locked join your roll when you next open the app.\n\nRest a finger on the shutter to lock exposure and focus, and lift it to take the picture. On the open iPhone Duo, choose Left under Shutter hand in Settings, Controls, to move the shutter to the other side."),
        Section(title: "Where your photographs are saved",
                body: "Every shot is kept twice. Film-Prograph keeps the negative in its own rolls, and adds the developed photograph to Apple Photos, in an album called Film-Prograph. When you shoot RAW, the RAW file is attached to that photo.\n\nWhen you edit a frame in Film-Prograph, the photo in Photos is updated to match. The negative itself is never changed.\n\nIf Photos access is off, or Photos can't take a picture, the frame is still kept in Film-Prograph and shows as not in Photos.\n\nImport opens photos from your library. Film-Prograph keeps its own copy, and your originals are never changed."),
        Section(title: "RAW, JPEG, HEIF and full resolution",
                body: "Choose Format and Size on the film’s edge, or in Settings › Controls.\n• RAW keeps the untouched sensor data, as a DNG file.\n• RAW + JPEG keeps both files for each shot.\n• HEIF makes small files; JPEG opens anywhere. Both are processed by Apple.\n\nIn Photos, a shot kept as RAW shows as RAW + JPEG even if you chose RAW alone: the photo is the film-developed picture, and the untouched RAW is attached to it.\n\nResolution is 12 MP or full resolution. RAW at full resolution needs ProRAW. Where this iPhone can't keep exactly what you chose, Film-Prograph uses the nearest it can and says so under the choices."),
        Section(title: "Lenses and the front camera",
                body: "The lenses stand round the shutter. Tap one, or slide along them for anything between. Where a zoom has no RAW, the processed photo is kept instead.\n\nThe flower is Macro: the ultra wide lens at 1×, focusing as near as it can. The key with two arrows turns to the front camera and back."),
        Section(title: "The iPhone Duo",
                body: "• Folded, Film-Prograph works as on any iPhone.\n• Open, the picture fills the screen. The gallery and Settings open in the right-hand pane, and the back and close keys sit in the side strip under the status icons.\n• Half open, like a laptop, the picture is on the top screen and the controls on the bottom.\n• Front-screen viewfinder: turn on Settings › Controls › Show the viewfinder on the front screen when open, and the people you photograph see the picture. It needs iOS 27.1 or later."),
        Section(title: "Recipes",
                body: "A recipe is a film and a set of edits. In the editor, save an edit as a recipe, then put it on other frames.\n\nTo share one, open a roll and tap Share recipe: it sends a .latrecipe file with the film and edits of the roll's newest frame. To add a recipe someone sent you, open the .latrecipe file from Messages, Mail, Files or AirDrop and choose Film-Prograph. It appears in your recipes. A recipe file holds no picture and nothing about you."),
        Section(title: "Exporting photographs",
                body: "In a roll, select the frames you want and tap Export, then choose Web, Wide colour, HDR or Print. Export makes copies for the share sheet; the negatives are always kept."),
        Section(title: "Freeing storage",
                body: "Settings › Storage shows how much space Film-Prograph uses, roll by roll. Delete RAWs removes a roll's frames from Film-Prograph; their photos in Apple Photos stay. Frames that are not in Photos would be gone for good, and Film-Prograph tells you before deleting them.\n\nTo remove one frame, open it and tap Delete. Developed previews are a cache that iOS can clear on its own when space runs low."),
        Section(title: "Camera or Photos access refused",
                body: "Open iPhone Settings › Apps › Film-Prograph, then turn on Camera and set Photos to Full Access (Limited Access works too). Settings › About in Film-Prograph shows both and has a key that opens iPhone Settings."),
        Section(title: "Reporting a problem",
                body: "Use Email support in Settings › Support, or write to badrinathgovindan2026@gmail.com.\n\nPlease say which iPhone you have, its iOS version, Film-Prograph's version (in Settings › About), what you did and what happened. A screenshot helps. Only send photographs you are happy to share."),
    ]
    /// The date the privacy policy was last changed, as shown at its top ("6 December 2026").
    static let privacyUpdated = "6 December 2026"

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }
}
