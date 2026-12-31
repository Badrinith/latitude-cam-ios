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
                body: "• The camera, to show the viewfinder, take photographs and film video.\n• The microphone, to record sound with video. iOS asks the first time you turn on Video. The microphone is on only while Video is on and the camera is open. The sound is kept only in the clips you film.\n• Video you film: each clip is written to Film-Prograph's own storage, moved to the same album in Photos when you stop, and then removed from Film-Prograph. If it can't be added, it is kept and tried again. If you film in ProRes or Log with a drive plugged in, the clip goes to that drive instead, and iOS asks you first.\n• Your Photos library, to add each photograph and clip to an album called Film-Prograph and to update it when you edit it in Film-Prograph. Film-Prograph asks for full access because it reads its own photographs and the clips in that album back, to show them, to check they are still there and to update them after an edit. A photograph or clip is deleted from Photos only when you delete it, and iOS asks you first. It doesn't browse, read, upload or change your other photos. Limited access works too.\n• Haptics, for the clicks you feel when you turn the dial. Turn them off in Settings › Haptics and sound.\n• Your location, only if you turn on Add location to photos in Settings › Controls. It is off until you do. Film-Prograph then reads where you are while its camera is open, on a locked iPhone too, and writes it into the photographs and video you take. It isn't sent to us or to anyone. Turn it off there at any time; photographs already taken keep theirs, and Export can leave it out. A photograph you import keeps the place already in its file."),
        Section(title: "What stays on your iPhone",
                body: "Film-Prograph keeps these in its own storage on your iPhone:\n• Negatives: the RAW (DNG) or processed file of each shot, with its film, your edits and the details the camera records: date, time and time zone, shutter speed, ISO, aperture, focal length, lens and iPhone model, and the place if you turned location on.\n• Your rolls, your saved recipes and the LUTs you add.\n• Developed previews. iOS may clear these when space runs low, and Film-Prograph makes them again from the negatives.\n• Your settings, such as the dial side and the file format.\n\nNone of this is sent to us or to anyone else. Like the data of any app, it is included in your iPhone backups (iCloud Backup or a computer) if you make them. Photographs added to Photos are synced by iCloud Photos if you have turned it on. Backups and iCloud are run by Apple, under Apple's privacy policy."),
        Section(title: "What leaves your iPhone, and only when you choose",
                body: "• Export and Share recipe open the iOS share sheet, and the files go wherever you send them. Exported photographs carry the capture details listed above and \"Film-Prograph\" as the software. They carry the place only if the photograph has one and Location says Included in Export. A recipe file holds only film and edit settings: no picture and nothing about you.\n• Email support opens your mail app with a message you write. We get only what you send.\n• Rate Film-Prograph opens Film-Prograph's page in the App Store.\n• Support on the web and Read it on the web open our web pages in Safari. They are hosted by GitHub Pages, which, like any web host, sees your IP address when you visit."),
        Section(title: "What we collect",
                body: "Nothing. Film-Prograph contains no analytics, crash-reporting, advertising or tracking code, and no third-party code that collects data. We don't sell or share data, because we don't have any.\n\nApple may pass us anonymous crash reports and usage figures if you have chosen to share analytics with app developers in iPhone Settings › Privacy & Security › Analytics & Improvements. You can turn that off there. The App Store also gives developers overall figures, such as numbers of downloads, that don't identify you."),
        Section(title: "Permissions, and how to change them",
                body: "Film-Prograph asks for the camera and for Photos the first time it needs them, and for your location only when you turn it on. Change any of them at any time in iPhone Settings › Apps › Film-Prograph. Settings › About in Film-Prograph shows whether each is allowed and opens iPhone Settings for you.\n\nWithout the camera, Film-Prograph can't take photographs. Without Photos, Film-Prograph still keeps every shot in its own rolls, but nothing is added to Photos."),
        Section(title: "Deleting your data",
                body: "• One frame: open it and tap Delete. If it is in Photos, the photo there goes too: iOS asks you first, and Photos keeps it in Recently Deleted for up to 30 days. Without access to Photos, the photo there stays.\n• A roll: Settings › Storage › Delete RAWs. Film-Prograph tells you first if any of its frames are not in Photos, because those will be gone for good.\n• Everything: delete the app. That removes everything Film-Prograph keeps. Photographs already in Photos stay; delete them in Photos, in the Film-Prograph album.\n\nWe hold none of your data, so there is nothing for us to delete or hand over. If you email us, we keep your message only as long as we need it to help you, and delete it whenever you ask."),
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

    /// The questions people ask, answered short, under the help guide in Settings. Written in docs/support.md too.
    static let support: [Section] = [
        Section(title: "Which film should I pick?",
                body: "For people, Petal 160 or Blush 400. For landscapes, Canyon 50 or Prism 100. For the street, Courier 200 or Boulevard 160. For true colour, Fjord 100 or Atlas 100. At night, Neon 500. In black and white, Slate 400 for soft greys or Grit 400 for punch."),
        Section(title: "Are these real films?",
                body: "\(filmStyle(FilmStock.all)) Each has its own colour, contrast and grain."),
        Section(title: "Can I use my own LUTs?",
                body: "Yes. In Settings, LUTs, tap Add a LUT and choose .cube files, or open one from Files with Film-Prograph. Use LUTs made for normal pictures (Rec. 709), not for Log. They join your films, for photos and video. On the locked camera the picture shows plain, and the photo gets its LUT when you next open the app. A look you share needs the same LUT on the other iPhone."),
        Section(title: "Why did a new roll start?",
                body: "A roll has one film. Load another partway through and it goes on a new roll; the app asks first. To change photos you already took, open the roll and tap Develop roll, or open one frame and tap Edit."),
        Section(title: "Where are my photos?",
                body: "In two places. Film-Prograph keeps the negative in its own rolls, and adds the developed photo to Apple Photos, in an album called Film-Prograph. If Photos access is off, the frame is still kept here and shows as not in Photos. The bin on a photo deletes both: Photos asks first, then keeps its copy in Recently Deleted for up to 30 days."),
        Section(title: "Does editing change the original?",
                body: "No. The negative is never changed, and Start over takes every edit off. When you save, the copy in Photos is updated to match."),
        Section(title: "RAW, HEIF or JPEG?",
                body: "Choose Format on the film’s edge or in Settings, Controls.\n• RAW keeps everything the sensor saw. Best for editing, largest file.\n• RAW + JPEG keeps both.\n• HEIF is small and looks good.\n• JPEG opens anywhere.\n\nRAW at full resolution needs ProRAW. In Photos, a RAW shows as the developed picture with the RAW attached."),
        Section(title: "Why is something greyed out?",
                body: "This lens, format or photo can’t do it. Tap it and the app says why. For example, some lenses have a fixed aperture."),
        Section(title: "Why is a control red?",
                body: "You set it, so the camera leaves it alone. Tap the A at the end of its scale to hand it back."),
        Section(title: "How do I blur the background?",
                body: "Turn on Depth before you shoot: pull the film up and tap it. It uses the 1× lens at 12 MP in HEIF or JPEG, and sets those for you. Then in the editor open Detail, Lens blur. Photos taken without depth can’t be blurred this way."),
        Section(title: "Camera Control opens another camera",
                body: "In the iPhone’s Settings, open Camera, then Camera Control, and choose Film-Prograph. A press then opens it, even from a locked iPhone. Press and let go: a long press can open Apple’s Camera. On a dark screen, the first press only wakes the iPhone. Once the picture shows, press again to shoot, and slide for the controls you chose in Settings, Camera Control. Open the app once after you change them."),
        Section(title: "Why didn’t the flash fire?",
                body: "On Auto it fires only when it is dark; choose On to fire every time. An iPhone that is too warm rests its flash and light until it cools. On the front camera the screen is the flash, so there is no steady light. Turning on Bracket turns the flash off."),
        Section(title: "What is written into my photos?",
                body: "Every photo carries its date, shutter, ISO, aperture, lens and film. Open a photo and tap the i to see them, with its resolution and file size. Tap again to put them away. The place is added only if you turn on Add location to photos in Settings, Controls. Export can leave it out."),
        Section(title: "Is there a faster way in?",
                body: "Hold the app’s icon on the Home Screen for Take a selfie, Choose a film, Pro controls and Edit the last photo. There is a button for the Lock Screen and Control Centre too."),
        Section(title: "Someone sent me a .latrecipe file",
                body: "It is a look. Open it from Messages, Mail or Files and choose Film-Prograph, and it joins your looks. It holds no picture and nothing about anyone."),
        Section(title: "Can I edit photos from other cameras?",
                body: "Yes. In Rolls, tap Import. Film-Prograph makes its own copy, and the original in Photos is never changed."),
        Section(title: "How do I free up space?",
                body: "Settings, Storage shows each roll’s size. Delete RAWs removes a roll’s frames from Film-Prograph; the photos in Apple Photos stay. Any frame that is not in Photos would be gone for good, and the app tells you first."),
        Section(title: "I said no to Camera or Photos",
                body: "Open iPhone Settings, Apps, Film-Prograph. Turn on Camera and set Photos to Full Access or Limited Access. Settings, About has a key that takes you there."),
        Section(title: "Does it film video?",
                body: "Yes, in your film’s look, in 4K at 24, 25, 30 or 60 frames a second, with stereo sound. Slide the switch by the shutter to the video camera. Clips go straight to Photos, and Clips in the gallery plays and edits them. The film can’t be taken off afterwards, except by filming in Log. If the microphone is off, clips have no sound: turn it on in iPhone Settings, Apps, Film-Prograph."),
        Section(title: "What are ProRes and Log?",
                body: "For colouring on a computer. ProRes keeps your film’s look in a very large, very clean file. Log shows the film on screen but saves the camera’s own flat picture; here it can only be trimmed. Only cameras that can film them offer Format. Plug in a drive and ProRes and Log clips go straight to it, not to Photos or Clips. ProRes at 60 needs one. ProRes takes about 6 GB a minute in 4K at 30."),
        Section(title: "What do you know about me?",
                body: "Nothing. There is no account, no tracking and no internet connection. Your photos leave this iPhone only when you share them, or through your own iCloud."),
        Section(title: "Something is broken",
                body: "Use Email support in Settings, Support. Please say what you did and what happened. The app’s version and your iPhone model are filled in for you. A screenshot helps."),
    ]
    /// The date the privacy policy was last changed, as shown at its top ("26 December 2026").
    static let privacyUpdated = "26 December 2026"

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }
}
