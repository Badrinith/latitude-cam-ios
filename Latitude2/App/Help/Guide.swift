import LatitudeKit

/// The help guide: every feature with a moving example, how to use it step by step, and one thing worth knowing.
enum Guide {
    struct Topic: Identifiable, Sendable {
        /// What the phone must have for the topic to be of use.
        enum Needs { case button, foldable }
        let title: String, mark: Mark, line: String, steps: [String], tip: String, demo: Demo
        var needs: Needs?
        var id: String { title }
    }

    static let groups: [(title: String, topics: [Topic])] = [
        ("Taking photos", [
            Topic(title: "Choose a film", mark: .film, line: "A film sets the colour, contrast and grain of the whole roll.",
                  steps: ["Tap the film key by the shutter, or slide left on the film’s name under the picture.", "Slide on. Each film comes in as three panes of glass: highlights, midtones, then shadows.", "In a hurry? Slide on the small marks below the names to run through them all.", "Tap the star to make one a favourite. Favourites come first, and holding the film key lists them.", "Stop on the one you want and it is loaded."],
                  tip: "A new film partway through a roll starts a new roll. The app asks first.", demo: .film),
            Topic(title: "Use the film’s edge", mark: .edit, line: "Each hole under the picture is a control.",
                  steps: ["Tap a hole to open its scale, then slide.", "Or hold a hole and slide, to change it without opening it.", "Pull the film sideways for more holes, or up to see them all.", "Tap the A at the end of a scale to give that control back to the camera."],
                  tip: "Red means you set it. White means the camera did.", demo: .edge),
            Topic(title: "Let the camera decide", mark: .auto, line: "Auto sets everything and tidies the controls away.",
                  steps: ["Tap the round A key. The holes close.", "Take pictures.", "Tap A again to get your own settings back."],
                  tip: "The film, lens and format stay as you chose them.", demo: .auto),
            Topic(title: "Focus and brightness", mark: .area, line: "Tap what matters. Slide for the light.",
                  steps: ["Tap the picture where it should be sharp.", "Slide right across the picture for lighter, left for darker.", "To focus by hand, open Focus and slide. What is sharp is edged in red.", "Tap the picture again to go back to automatic focus."],
                  tip: "Turn on Peaking to keep the red edges on all the time.", demo: .focus),
            Topic(title: "Take the picture", mark: .shutter, line: "The shutter fires when you lift, not when you press.",
                  steps: ["Rest a finger on the shutter. Light and focus lock.", "Move the phone to frame it.", "Lift to shoot, or slide off to let it go."],
                  tip: "Light runs through the glass, then the photo runs along the film into the Photos key. A red thread goes round the key until the photo is in Photos.", demo: .shutter),
            Topic(title: "Flash and steady light", mark: .flash, line: "A flash for the moment, or a light that stays on.",
                  steps: ["Pull the film up and tap Flash.", "Choose Auto and it fires only when it is dark, or On to fire at every photo.", "Go on to 25, 50, 75 or 100% for a steady light. What you see is what you get.", "In video, Auto lights a clip that starts in the dark. A steady light works there too."],
                  tip: "The flash sets its own exposure, so it and a bracket take turns. A steady light is off while you are away from the app.", demo: .flash),
            Topic(title: "Self-timer and bracket", mark: .timer, line: "Time to run, and three chances to get the light right.",
                  steps: ["Pull the film up and tap Timer. Choose 3 or 10 seconds.", "Tap Bracket and choose ±1 or ±2.", "Press the shutter. The bracket takes a darker, a normal and a lighter frame."],
                  tip: "Press the shutter again to stop the countdown.", demo: .timer),
            Topic(title: "Lenses, macro and selfies", mark: .flower, line: "Every lens stands round the shutter.",
                  steps: ["Tap a lens, from .5× to the longest this iPhone has.", "Slide along them for anything in between.", "Tap the flower for Macro, a few centimetres away.", "Tap the two arrows for the front camera, and again to come back.", "For a selfie, tap Mirror over the shutter. Red keeps it as you see it, clear keeps it as others see you."],
                  tip: "Where a zoom has no RAW, the processed photo is kept instead.", demo: .lens),
            Topic(title: "Helpers on the picture", mark: .grid, line: "Aids you can see and the photo never keeps.",
                  steps: ["Pull the film up to see all the controls.", "Tap Grid for thirds and a level. The level turns red when you are straight.", "Tap Histogram for the spread of light, or Print for live data on the film’s edge.", "Tap Clipping for stripes on what is too bright, and Peaking for edges on what is sharp."],
                  tip: "Red means on. Tap again to turn one off.", demo: .helpers),
            Topic(title: "Camera Control", mark: .button, line: "The button on the side of the iPhone can do more than shoot.",
                  steps: ["Press it to take a picture.", "Slide on it to change zoom, exposure, film or the control you used last.", "Choose what it changes in Settings, Camera Control: Everyday, Manual, Zoom only or Your own.", "To open the app with it, choose Film-Prograph in the iPhone’s Settings, Camera, Camera Control.", "Press and let go: a long press can open Apple’s Camera. On a dark screen, the first press only wakes the iPhone."],
                  tip: "It works from a locked iPhone too, with your film on the picture. Those photos join your roll when you next open the app.", demo: .button, needs: .button),
            Topic(title: "On the iPhone Duo", mark: .duo, line: "Closed, half open or flat, the camera follows.",
                  steps: ["Stand it half open like a laptop: picture above, controls below.", "Hold it open sideways: the controls and the editor’s tools stand in a column at your thumb. Slide up or down.", "Turn on Front to show people how they look on the front screen.", "Choose the side of the shutter in Settings, Controls, Shutter hand."],
                  tip: "The front screen needs iOS 27.1 or later.", demo: .duo, needs: .foldable),
        ]),
        ("Video", [
            Topic(title: "Photo or video", mark: .flipCamera, line: "One switch, right by the shutter.",
                  steps: ["Tap the switch by the shutter. Its red bead slides over to the video camera.", "Or put a finger on the bead and slide it across.", "Tap or slide again to go back to photos."],
                  tip: "The switch steps out of the way while you film.", demo: .mode),
            Topic(title: "Film a video", mark: .video, line: "The same film, moving, with sound.",
                  steps: ["In video, tap Frames for 24, 25, 30 or 60 a second.", "If your iPhone has them, tap Format for ProRes or Log.", "Press the shutter to start. The frame turns red and the clip’s time runs on the film’s edge.", "Slide on the picture for the light, or along the lenses to zoom in, while you film.", "Press again to stop. The clip runs into the Clips key, and goes to Photos, in the Film-Prograph album."],
                  tip: "Auto light and white hold still while you film, so nothing pumps or shifts.", demo: .video),
            Topic(title: "Watch your clips", mark: .play, line: "Every clip, on a page of its own.",
                  steps: ["In video, tap the Clips key. From Rolls, tap Clips at the top.", "Tap a clip to open it. Tap the picture to play or pause, and swipe sideways for the next one.", "Slide along the film below to find a moment. You feel each picture go by.", "Tap Share to send it, or the bin to delete it: it runs into the bin like film. Photos asks before anything goes."],
                  tip: "The line above the film gives the clip’s size, frames a second and file size.", demo: .watch),
            Topic(title: "Edit a clip", mark: .trim, line: "Cut it, pace it, colour it.",
                  steps: ["Open a clip and tap Edit. Pull the red ends of the film to cut it shorter.", "Tap Speed for ¼× to 4×, or Sound for the volume and a fade in or out.", "Tap Light or Colour, choose a tool and turn the dial.", "Tap Frame for the shape, zoom, turn and mirror.", "Hold the picture to see it as filmed. Tap the tick to save. The clip changes in Photos too."],
                  tip: "What you filmed is kept. Open Edit again to change any of it or put it all back.", demo: .clip),
        ]),
        ("Rolls and sharing", [
            Topic(title: "Look back at your roll", mark: .reel, line: "Negatives are always kept, so nothing is final.",
                  steps: ["Tap the last photo beside the button. Slide the row under it and tap any photo of the last 36. The arrow goes back.", "Pinch to look closer. Tap Roll for the contact sheet, Edit to change it, or the i to see how it was taken.", "Tap Develop roll to put another film on every frame.", "In Rolls, tap Import to bring in photos you already have.", "Tap the bin on a photo, at the camera or in its roll. Photos asks, then its copy there goes too."],
                  tip: "Open a frame and tap Negative to see what is kept, and which films can hold its light.", demo: .roll),
            Topic(title: "How a photo was taken", mark: .caption, line: "The settings, the place and the file, behind one key.",
                  steps: ["Open a photo from its roll, or wind back to it at the camera, and tap the i.", "Read the shutter, aperture, ISO, white balance, camera, resolution and file size.", "Tap the i again to put the card away. In a roll you can also swipe up on the photo for it, and down to close it.", "To keep the place too, turn on Add location to photos in Settings, Controls."],
                  tip: "Export can leave the place out of a copy.", demo: .info),
            Topic(title: "In and out of pages", mark: .outside, line: "Things grow when you open them and go back where they were.",
                  steps: ["Tap a roll, a photo or a clip. It grows to fill the screen.", "Tap the arrow, or swipe down, to go back a page. Swipe left on a roll, or past the last photo, for the camera.", "Pinch a photo to look closer. Tap it to clear the controls away.", "Leave an editor with its cross or its tick. A swipe never closes one, so no work is lost."],
                  tip: "Keys and dials click under your finger. Turn that off in Settings, Haptics and sound.", demo: .pages),
            Topic(title: "Looks", mark: .recipe, line: "Save an edit once, use it for ever.",
                  steps: ["In the editor, open Film, tap Looks, then All looks.", "Tap Save this look and name it.", "On another photo, open All looks and tap it.", "To send one, open a roll and tap Share recipe."],
                  tip: "Copy this edit and Paste do the same for a single photo. Each photo keeps its own crop and repairs.", demo: .look),
            Topic(title: "Export", mark: .share, line: "Copies made for where they are going.",
                  steps: ["Open a frame and tap Share, or tap Select in a roll and choose frames.", "Choose Web, Wide colour, HDR or Print.", "Tap Share for the share sheet, or Export to save to Files."],
                  tip: "Only a copy leaves. The negative stays as it is.", demo: .export),
        ]),
        ("Editing", [
            Topic(title: "How the editor works", mark: .slide, line: "One bar, one dial, one tool at a time.",
                  steps: ["Open a photo and tap Edit.", "Tap a group on the bar: Film, Light, Colour, Detail, Frame or Repair.", "Tap a tool, then turn the dial, or slide sideways on the photo.", "Swipe up or down on the photo for the next tool.", "Hold the photo to see it without your edits. Then tap Save."],
                  tip: "Undo and Redo go back and forth as far as you like. The negative is never changed.", demo: .edit(.first)),
            Topic(title: "Film and effects", mark: .film, line: "Change the film after the fact.",
                  steps: ["Tap Film and pick one from the strip. The LUTs come after the films.", "Turn the dial for its strength.", "Tap Effects for push, grain, fade, halation, glow, light leak and dust."],
                  tip: "Halation is the red glow film gets round bright lights.", demo: .edit(.films)),
            Topic(title: "Light and curve", mark: .light, line: "Save a bright sky, open a dark corner.",
                  steps: ["Tap Light, then Auto for a good start.", "Turn Highlights down to bring back a bright sky.", "Turn Shadows up to see into the dark.", "Open Curve and drag its points for finer control, in all colours or in red, green or blue."],
                  tip: "Whites and Blacks move only the very brightest and darkest parts.", demo: .edit(.light)),
            Topic(title: "Colour", mark: .colour, line: "Warm it, calm it, or change just the blues.",
                  steps: ["Tap Pick white, then something on the photo that should be white or grey.", "Turn Temperature for warmer or cooler.", "Open Colours to change one colour by itself. Pick from the photo finds it for you.", "Open Grading to tint the shadows, midtones and highlights."],
                  tip: "Skin sits in orange. Turn its brightness, and leave its hue alone.", demo: .edit(.colour)),
            Topic(title: "Detail", mark: .detail, line: "Crisper, softer, or less foggy.",
                  steps: ["Turn Sharpen for crisper edges.", "Texture works on fine detail, Clarity on larger shapes.", "Dehaze clears a misty view.", "Noise and Colour noise smooth a dark photo."],
                  tip: "Lens blur works on photos taken with Depth turned on.", demo: .edit(.detail)),
            Topic(title: "Frame", mark: .crop, line: "Straighten, crop, turn and finish.",
                  steps: ["Tap Level it to straighten from the horizon, or turn Straighten yourself.", "Choose a Shape, then drag the corners.", "Use Rotate, Flip, Vertical and Horizontal to put a building upright.", "Finish with Vignette, a Border or a Date stamp."],
                  tip: "Reset the crop brings back everything outside it.", demo: .edit(.frame)),
            Topic(title: "Edit one part", mark: .area, line: "Areas change what you choose and leave the rest alone.",
                  steps: ["Tap the round key at the right of the bar.", "Add a subject, gradient, oval, brush, bright parts, one colour or depth.", "Drag it into place, or paint with a finger.", "Now choose Light, Colour or Detail. Only that part changes."],
                  tip: "Inside out swaps the part for everything around it. Show tints it red so you can check.", demo: .edit(.areas)),
            Topic(title: "Repair", mark: .heal, line: "Dust, crumbs and small regrets.",
                  steps: ["Tap Repair, then Find dust to heal every speck it sees.", "Tap Heal, then a spot on the photo, to blend it away.", "Tap Clone, then a place, to copy another part over it.", "Drag a spot to move it. Turn Size and Opacity on the dial."],
                  tip: "A photo keeps up to 100 repairs, and each can be taken off again.", demo: .edit(.repair)),
        ]),
    ]

    /// The groups with only the topics this phone has a use for.
    static func shown(foldable: Bool, button: Bool = ButtonMode.hasButton) -> [(title: String, topics: [Topic])] {
        groups.map { g in (g.title, g.topics.filter { $0.needs == nil || ($0.needs == .button ? button : foldable) }) }
    }
}
