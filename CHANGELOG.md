# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Added

- **Lights behind an Insteon hub.** The hub cannot list them, so add each one by
  the address on its label, then turn it on, off or dim it. The app cannot tell
  whether a light did it. Not yet tried on real hardware.
- **Twinkly lights take commands.** They want a login first, which the app now
  does by itself, in groups too. Setting a colour also shows it. Not yet tried
  on real hardware.
- **Type on an LG TV from the phone.** Select a text field on the TV, type the
  text in the app and send it, with an Enter key beside it. The Volume slider
  now shows where the volume is. Not yet tried on real hardware.
- **Open an app on an Android TV or a Samsung TV.** Pick a common one, or type
  its link or id. What you typed is offered again next time. Not yet tried on
  real hardware.
- **Pair with a Vizio TV.** The TV shows a PIN, you type it in the app, and the
  remote works from then on. Changing the input now works too. Not yet tried on
  real hardware.
- **Turn a sleeping TV on from the phone.** LG, Samsung, Hisense and Panasonic
  TVs get a Turn on key on their remote, which sends a wake signal (Wake-on-LAN);
  Philips, Sony and Vizio TVs offer it when they do not answer. The app asks for
  the TV's MAC address when it does not know it. A group's On wakes them too.
  The TV must allow it in its settings. Not yet tried on real hardware.
- **More of what Wi-Fi devices can do.** Commands that no control used are now
  under "More commands" on the device's screen: number keys on a Vizio TV,
  presets on a Bose SoundTouch, pause and resume on an OpenEVSE charger. Resume
  asks first. Lights gain theirs on the light card: WiZ scenes by name, night
  mode on a Mi-Light bridge, speed on an SP108E. A SoundTouch's volume can now
  be set. Not yet tried on real hardware.
- **Change or forget a saved code for a Wi-Fi device.** A mistyped access code,
  or one that changed on the device, can be entered again. When the device
  refuses the saved code the app now says so and asks for it. Not yet tried on
  real hardware.
- **Temperatures in °C or °F.** Choose one under More, Temperature units, and
  every reading is shown in it. You still set a device in its own unit, with
  yours beside it. Not yet tried on real hardware.
- **Share saved readings as a spreadsheet file.** Blood pressure, oximeter
  sessions and any other saved readings, as CSV, only when you ask. Not yet
  tried on real hardware.
- **A history for more than rangefinders.** Scales, thermometers, breathalysers,
  probes and air monitors now keep their readings on the phone, with a chart.
  Not yet tried on real hardware.
- **Open a radio backup as a plan.** The Radio tab lists the copies read off
  your radios and opens one, or a backup file, as a new channel plan without
  the radio. Not yet tried on real hardware.
- **Import a CHIRP CSV.** Bring a channel list saved by CHIRP in as a new plan,
  or into one you have. Rows the app cannot hold are left out, each with the
  reason.
- **Tones and scan skip in the channel editor.** Set a channel's transmit and
  receive tone (CTCSS or DCS, inverted too), and leave a channel out of
  scanning. Not yet tried on real hardware.
- **Sign out of eufyMake.** The eufyMake sign-in screen shows which account is
  signed in and can remove it with its printers' keys. One printer can be
  forgotten from its own screen. Not yet tried on real hardware.
- **A menu on every device's screen.** Rename the device, put it in a group or
  forget it without going back to Saved devices. Forgetting a radio from its own
  screen can now be undone. Not yet tried on real hardware.
- **Name your devices.** Give any saved Bluetooth or Wi-Fi device or radio a
  name of your own, from Saved devices. It shows in groups, in the printer list
  and at the top of the device's screen. Not yet tried on real hardware.
- **Devices from 95 more specs are recognised.** What the app can do with each
  one is what its spec describes; most have not been tried on real hardware.
- **LED panels: write text, add a picture or a GIF.** Text can be any colour,
  can have emoji in it, and scrolls on panels that play animations. Photos and
  GIFs are fitted to the panel. Also new in the editor: any colour, fill, undo
  and redo, flip, move and invert.
- **Pictures and animations on newer LEDs2RAVE4 Dream Skins and other iLEDColor
  panels, and on CoolLEDX signs.** The app could only turn them on and off, or
  set a sign's brightness and speed. A CoolLEDX sign shows seven colours. Not
  yet tried on real hardware.
- **Leave an animation on the panel.** Panels that can hold one now play it by
  themselves after you disconnect, iDotMatrix, iPixel and SpotLED among them.
  Not yet tried on real hardware.
- **A clock, countdown, stopwatch or scoreboard on any LED panel**, kept up to
  date for as long as the editor is open.
- **Scenes, effects, music modes, white light, clocks and timers for Bluetooth
  LED lights**, by name where the maker's app names them: Govee scenes and
  music modes, all 213 effects of the Lotus Lantern family, and more. They were
  rows of numbers in the command list before. Not yet tried on real hardware.
- **Lights that follow music, using this phone's microphone.** Works with
  Bluetooth lights that take a colour, and iPixel panels. The sound is not
  recorded or sent anywhere, and it stops when you leave the app. The light
  swells rather than flashes.
- **More buttons for Bluetooth LED lights and panels**: brighter, dimmer, faster
  and slower on the SP105E, next and previous effect, play and pause, invert,
  and a panel's torch. Not yet tried on real hardware.
- **Set a device's clock from the phone in one tap**, for radon meters,
  radiator valves and others whose clock had to be dialled in field by field.
  Not yet tried on real hardware.
- **Settings that were hidden under Advanced.** A thermometer's units or a radon
  meter's alarm now have a card of their own, and the settings of a mug or a toy
  that also has a light are back in sight. Not yet tried on real hardware.
- **Set a blind part way** on SOMA and AM43 blind motors, which only offered
  open, stop and close until they had said where they were. Not yet tried on
  real hardware.
- **Warm to cool white, in kelvin**, on Philips Hue, Casambi and GE Cync
  Bluetooth lights. It was an unlabelled slider of the device's own numbers. Not
  yet tried on real hardware.
- **Type a number that has no upper limit**, such as an Anova cooker's timer,
  which moved one minute per tap. Not yet tried on real hardware.
- **Effects on Happy Lighting strips and BanlanX SP6xxE controllers**, with
  their speed or mode beside them. Not yet tried on real hardware.
- **A refresh button on readings the device does not send by itself**, such as
  a battery level. They kept their first value until you reconnected. Not yet
  tried on real hardware.
- **A colour for Philips Hue bulbs over Bluetooth.** They could only be dimmed
  and warmed. Not yet tried on real hardware.
- **The other colours of a light or mask**: text and background on LED masks and
  glasses, one colour across an iDotMatrix, the second and third colours of a
  motorcycle strip. Philips Hue's Bluetooth effects have names. Not yet tried on
  real hardware.
- **WLED's effects by name**, read from the controller, with a box to search
  them. The app had no control for them. Not yet tried on real hardware.
- **A colour for IKEA TRADFRI colour bulbs**, which turns the bulb on if it is
  off. Not yet tried on real hardware.
- **Movement, speed, brightness, blink and border on LED name badges.** A
  message longer than the badge scrolls whole, and the badge's rows can be set.
  Not yet tried on real hardware.
- **Any colour for a light**, by slider or colour code, beside the swatches.
- **Hello Fairy lights and SugarFur Light DJ controllers can be given a
  colour.** They had no colour control at all. Not yet tried on real hardware.
- **Set one colour on a whole group of lights**, Bluetooth and Wi-Fi together. A
  light that cannot show the colour is left as it was, and says so. Not yet
  tried on real hardware.
- **A paired Hue bridge can join a group of lights.** The group then switches
  and dims every light on that bridge. Not yet tried on real hardware.
- **IKEA gateway scenes.** Each room's scenes are under it, to recall with a
  tap. Not yet tried on real hardware.
- **Add a remote or sensor to an IKEA gateway, or restart the gateway**, from
  its menu. Not yet tried on real hardware.
- **Print a label from a Bluetooth label printer's own page.** A P-touch Cube
  had only a pairing check there, and a Brother QL could not print over
  Bluetooth at all. Not yet tried on real hardware.
- **Darkness and label stock for Bluetooth label printers**, remembered for each
  printer. Every label went out at one darkness, as a gap label, before. Not yet
  tried on real hardware.
- **Say how long your labels are**, and text is centred on the label rather than
  running into the gap after it. Without that a label is as long as what is on
  it, as before. Not yet tried on real hardware.
- **Cancel a label print**, partway through a label where the printer has a way
  to stop, and otherwise after the copy it is on. A networked Brother QL is sent
  every copy at once, so it has no Cancel. Not yet tried on real hardware.
- **Leave copies uncut on a networked Brother QL.** With a continuous roll,
  several copies can come out as one strip, cut at the end. Not yet tried on
  real hardware.
- **Save a label to print again**, on any printer. A label with today's date on
  it gets the date of the day you print it. Saved labels stay on this phone.
- **Print any page of a PDF on a label printer, or all of them.** Only the first
  page could be printed, with nothing to say there were more. Not yet tried on
  real hardware.

- **Get a Rabbit Air purifier's key by setting it up over Bluetooth.** Wherever
  the app asks for the key it now offers that beside typing in the one from the
  Rabbit Air app, and says that a new key locks that app out.
- **Faster spec-pack downloads.** When a pack publishes a one-file copy of its
  specs less than a week old, the app downloads that instead of fetching
  hundreds of files one by one. The size limit for a pack is now 64 MB, up from
  16 MB, which the default pack was close to reaching.

- **Green Mountain pellet grills over Wi-Fi.** See the grill and probe
  temperatures, set them, and turn the grill on and off. Turning it on lights a
  fire, so the app asks every time, never sends it twice, and leaves it out of
  groups. Turning it off never asks. Not yet tried on real hardware.
- **BGH Smart air conditioners.** Mode, temperature, fan and off, with the room
  temperature, over your own network. The app asks before a mode that can heat.
  Not yet tried on real hardware.
- **Pick an app or input on an LG webOS TV**, from the TV's own list, and turn
  a Hisense VIDAA TV off while it is on. Not yet tried on real hardware.
- **The Wi-Fi scan finds Green Mountain grills, Slingboxes and BGH air
  conditioners.** Not yet tried on real hardware.
- **Android TV and Google TV remotes.** Pair by typing the code the TV shows,
  then use its keys, volume and inputs, and see what app is open. Not yet tried
  on real hardware.
- **IKEA TRÅDFRI gateways.** Pair with the code on the gateway's label, then
  control its lights, groups, outlets and blinds without IKEA's app. Blinds ask
  before they move. Not yet tried on real hardware.
- **Tuya Wi-Fi gas alarms.** Enter the alarm's local key to see its readings,
  test it and set its sound. Anything that could silence it asks first. Not yet
  tried on real hardware.
- **Bluetooth Classic devices, straight from the catalogue.** Some gadgets are
  found over Bluetooth Low Energy but only talk over an older serial link. On
  Android and Linux the app now opens that link: the A170 pill box shows its
  battery, ring and sound, sets its clock and clears alarms. Paired OBD-II
  readers can ask a car for its VIN and stored fault codes, shown as the raw
  reply for now. Soundcore audio, Canon Ivy printers, Parrot Zik headphones and
  Beddit sleep trackers have their commands too. None of it has been tried on
  the real devices yet.
- **Standard Bluetooth devices, whoever made them.** Heart rate straps,
  thermometers, scales, blood pressure cuffs, pulse oximeters, glucose meters,
  bike and running sensors, power meters, gym machines and weather sensors that
  follow the Bluetooth standard now show their readings instead of raw bytes.
  Key finders can be made to alert. Not yet tried on real hardware.
- **Controls for standard gym machines, bike sensors and clocks.** Any treadmill,
  bike or rower that follows the Bluetooth standard can be started, paused,
  stopped and given a speed, incline, resistance or power. A treadmill gets big
  buttons, asks before the belt starts, and offers no speed slider until it has
  said how fast it goes. Power meters can be zeroed, bike and running sensors
  reset, and standard clocks set to the phone's time. Not yet tried on real
  hardware.
- **More standard Bluetooth devices.** Speakers, headsets and hearing aids that
  follow the Bluetooth LE Audio standard: volume, mute, inputs, hearing presets,
  and play, pause and skip. I/O modules: every switch and meter on its own, with
  its own name and unit; turning something on asks first. Glucose sensors: the
  reading, trend and sensor status, for information only, not for deciding on
  treatment. Also door and motion sensors, position and speed sensors, air
  quality, noise and pollen readings, device clocks, and whether a battery is
  charging. A Bluetooth keyboard or mouse now says to pair it in the phone's
  settings instead of showing raw bytes. Not yet tried on real hardware.
- **Stored readings can be counted and stopped** on standard glucose meters and
  pulse oximeters. Not yet tried on real hardware.
- **Devices that hang up on a quiet phone stay connected.** While a device's
  screen is open the app now sends the small message its maker's app does, for
  Govee lights, Acaia scales, Even G1 glasses, Marstek batteries and others. Not
  yet tried on real hardware.
- **Bluetooth Classic devices connect when you tap them.** Pill boxes, label
  printers and paired serial modules no longer open to a second Connect button.
  A device with a safety warning still waits for you to accept it.
- **Easee chargers, Orbit B-hyve hose timers and GE Cync lights over
  Bluetooth**, with your own details and no cloud: a charger's PIN and serial
  number, or the key from your Orbit or Cync account. Turn charging on and off,
  set its current and light; open and shut each valve; switch, dim and colour a
  light. Letting current or water flow asks first, and stopping never does. Cync
  is not on iPhone and iPad yet. Not yet tried on real hardware.
- **Alarms on the A170 and A1310 pill boxes.** Set times, which the box keeps
  and rings without the phone. The app sets the box's clock with them. An A170
  can ring every day, on the weekdays you pick or once; an A1310 only every
  day. Not yet tried on a real box, so check that the first ones ring on the
  right day.
- **Controls that were listed but missing.** The 94Fifty basketball's drills and
  power buttons, the Parrot Zik's concert hall and auto power off choices, and
  the Anova cooker's timer. Not yet tried on real hardware.
- **Big Ass Fans i6, es6 and Haiku fans on firmware 3.** Speed, light, Auto
  Comfort, motion sensing and the rest of the fan's settings, over your own
  network. Not yet tried on a real fan.
- **Fourteen more devices in the catalogue**, from the refreshed specs, among
  them Keiser bikes and PetSafe trainers.
- **A serial terminal.** Open any USB serial adapter, or a paired Bluetooth
  serial module such as an HC-05, from the USB tab: pick a speed, type text or
  hex, and see what comes back.
- **Brother label printers over Bluetooth on Android**, with the same setup as
  on Linux. Not yet tried on a real printer.
- **Look radio channels up by ZIP or postal code**, US or Canadian, without
  sharing your location. "Suggest channels" takes one under "Enter by hand",
  and finds it on the phone with no network.
- **Radtel RT-950 Pro over Bluetooth.** Read a radio's channels,
  write a plan and restore a backup over its own Bluetooth. It uses
  channels 1–960: on older
  firmware, the memory behind 961–990 may hold the radio's calibration. Not yet
  tried on a real radio. The plain RT-950 is a different radio and is refused.
- **Canadian repeaters.** A search in or near Canada now asks RepeaterBook for
  the provinces in range, where it used to ask only for US states.
- **Opening a Bluetooth device now looks inside its services.** Cheap modules
  put unrelated products behind the same service id, so the app also checks what
  each service holds before deciding what a device is. It asks you less often,
  and still asks when two types really do look the same.
- **Better guesses between look-alike Bluetooth devices.** When two types fit a
  device equally well, the app now also goes by the service data it broadcasts,
  such as a Xiaomi product number, and then by its name. A device you have
  renamed is no longer marked down for it.
- **Controls for a lot more lights and LED signs**, most of them straight from
  the catalogue with no code of their own: iPixel Color panels, CoolLEDX
  signs, iDotMatrix panels, LED helmets, the Magic Home and SP108E Wi-Fi
  controllers, Furby Connect's moods, the Lumalou clock and Marshall's
  equalizer presets. None of it has been tried on the real devices yet.
- **Casambi lights.** Connect to any light in a Casambi network, sign in once
  with the network's password (or type its key), and dim, colour or switch
  every light, one group, one light or a scene. After that it is Bluetooth
  only. The password goes to Casambi and is not stored. The app cannot yet
  show what a light is currently set to.
- **Wyze Bulb Color and Light Strip over your own network**, with no trip
  through Wyze. It needs the light's key, which only your Wyze account's
  device list has, and it asks you to confirm the model and firmware first:
  these commands were only ever checked on certain ones.
- **Haiku and other SenseME fans from Big Ass Fans**: speed, direction, light,
  Whoosh, sleep and Smart Mode, over your own network. The app asks the fan
  which model it is and shows only what that model has.
- **Pictures and animations on iPixel Color and SPOTLED panels.** Pick a photo
  or draw one, and the panel keeps playing it after you disconnect. SPOTLED
  panels also get brightness and screen orientation.
- **Add a Wi-Fi device by its address.** Some devices never announce
  themselves, so a scan cannot find them. Tap the new button on the Wi-Fi tab,
  type the address your router shows and pick what the device is. A device a
  scan found but could not name has the same way in, under "I know what this
  is".
- **Settings a card did not know how to draw now get a control**, a slider or
  a menu, wherever the catalogue says which values are allowed, even on a
  device that never reports what it is set to: a TiVo's channel, webOS and
  Hisense volume, a Viera's apps, an Ember mug's temperature. They used to
  be listed as "no control here yet".
- **Say what a Bluetooth device is.** If the app names one wrongly, or not at
  all, choose its type yourself. The types that share a Bluetooth service with
  it come first, and you can search the rest. "Change" takes the choice back.
- **The eufyMake E1 has its own ad**, for refills, filters and cleaning
  supplies. The ad bar is now under UV printers, Hue bridges, radios and the
  USB tab too, which had none.
- **The Johnson LDM330 laser meter's past measurements are listed**, with the
  time of each, and are still there the next time you connect. These are the
  ones the app received: it cannot fetch what the meter saved to its own
  clipboard.
- **Controls for four more Bluetooth devices.** The Anova Precision Cooker Mini
  can be set, started and stopped, and shows its water temperature, state and
  timer; it asks before it heats, and shows which unit it is using. A Hunter
  NODE-BT sprinkler controller takes your PIN once, then waters either station
  for up to five minutes, stops, and shows its battery and state. The Yogasleep
  Dohm Connect has its power switch and fan speed, and Bose Sleepbuds II their
  volume. Stopping never asks. Not yet tried on real hardware.

- **BIO-key TouchLock padlocks.** The app pairs with one that hides its
  controls until then, keeps the password you type in, and can press Unlock,
  asking first every time. The spec has never seen a lock open this way, and it
  has not been tried on a real one.
- **Radios can be found in the pairing guide.** A search there for a radio now
  points at the Radio tab.
- **The licences of the Rust parts are listed** with the others under About,
  and About says which version you have.

### Changed

- **A eufyMake E1 on your own network is controlled there, not through
  eufyMake's cloud.** Its status, its cleanings and care go straight to the
  printer when your phone is on the same network, and the printer page says
  "On this network". Away from home the app falls back to eufyMake's cloud and
  says "Through its maker's cloud" instead. You can also home its head. Tried
  on one E1. Printing from the app, scanning the bed and its light are still
  not possible.
- **A eufyMake printer found by the Wi-Fi scan opens when tapped**: its own
  page if you have signed in to eufyMake, and the sign-in if you have not.
- **iPhones and iPads now need iOS 15 or later**, up from iOS 13. From April
  2027 Apple refuses App Store uploads that target anything older. Every
  device that runs iOS 13 or 14 can update to 15, so no hardware is dropped.
- **Brother's Bluetooth Classic label printers are not offered on iPhone and
  iPad for now.** The "Bluetooth label printers" card on the Nearby tab says
  so, where it used to open a list of accessories. An iPhone opens such a
  printer only to an app that Brother has signed off, which this one does not
  have yet. Android and Linux are unchanged.
- **"Turn all on" and "Turn all off" ask first when a group is more than
  lights, screens and speakers.** The question names each of the others and what
  it would switch: a slow cooker, or whatever a smart plug powers. Nothing is
  sent unless you say yes. A device that turns out to be something else by then,
  like a plug where there was a bulb, is left alone.
- **Demo mode keeps to itself, and what it shows works.** Its Wi-Fi devices
  answer, its workshop printer does not run dry, and every screen says DEMO. It
  has settings, files and secrets of its own, apart from the ordinary app's on
  the same phone, and sends nothing to the network.

- **Linux starts without asking for your keyring password.** If the keyring is
  locked or missing, the app runs anyway and says that passwords last only until
  you close it. Opening the app twice brings the first window forward.
- **A long, empty Bluetooth scan says what to try** after 30 seconds.
- **Weather readings are rounded** to what the sensor can measure.

### Fixed

- **A Beurer BM92's readings decode correctly.** The app read its numbers back
  to front, and took the irregular heartbeat flag from the wrong byte. The app
  also recognises the BM69 now. Not yet tried on real hardware.
- **An OBDLink MX+ is driven over classic Bluetooth**, which is what its maker
  says it has. Not yet tried on real hardware.
- **A UREVO walking pad's Start button sends the right command, and its speed
  slider shows real numbers.** Start used to need a value nobody knew, and the
  slider ran from 0 to 255. The slider now goes from 1.0 to 4.0 and names no
  unit, because the pad reads the number in km/h or mph, whichever it is set
  to. Not yet tried on real hardware.
- **Sony Bravia remote keys carry the TV's pre-shared key.** Every key press
  went out without it, so a TV that asks for one refused them all, and a press
  that worked was reported as a failure. Not yet tried on real hardware.
- **LED space panels over Wi-Fi are sent each message whole.** The app put a
  length in front of every message and cut long ones into pieces. The maker's
  own app does neither. Not yet tried on real hardware.
- **A Matter device waiting to be added no longer counts as an unexpected
  service** on a device that announces it beside its own.
- **Radios: a channel no longer inherits its slot's scramble or
  encryption.** A new or moved channel kept the signalling, PTT ID,
  scramble, AM, encryption and FHSS settings of whatever was in its slot
  before. Those now stay only with the channel they belong to. On the
  RT-950 Pro, airband channels are written AM and every other channel FM.
- **Radios: a write asks before channels that transmit outside the factory
  bands**, naming each one. No writes nothing.
- **RT-950 Pro: the write waits 0.6 s after the APRS block**, as CHIRP does,
  and a channel write leaves that block out when it has not changed.
- **A device called only "Radtel" or "walkie-talkie" is a radio only if it
  advertises the radio's serial service.** Before, any such device was
  offered as one.
- **A cooker's start or unit change always asks first.** A send of zeros was
  taken for a stop and went without the question, so changing an Anova Mini
  to Celsius skipped its idle check. Only a real stop, such as an Easee
  charger's 0 A, now goes straight away.
- **A standard treadmill's speed is set only from its card**, which waits for
  the treadmill to say how fast it goes. The command list below no longer
  offers the standard's 25 km/h at one tap.
- **A group's pride mode no longer tries to draw a panel 65535 pixels wide**
  when a panel with no stated limit reports that size.
- **Keep-alive writes stay at least 250 ms apart**, whatever a spec says.
- **A garbled Tuya reply cannot crash the app on 32-bit phones.**
- **Signing in to eufyMake works again up to the password check.** eufyMake now
  turns away any app that does not say which one it is, with "code 10000:
  Failed to request", whatever the email and password. The app now says, and no
  longer blames the password when that happens. When eufyMake emails you a code,
  there is a field for it. A failed sign-in no longer empties the form. Each
  step is in the log too, without the email, password, code or keys. Not yet
  tried with a real account.
- **A eufyMake E1 on your own network is searched for the way its own software
  does it**: from the same port, and on every network the device is on. A scan
  can now list one by its ID, without signing in. Not yet tried from the app
  with a real printer.
- **The diagnostics log says how far a eufyMake printer got**: which printers
  and keys the account gave, where the app looked on your network and who
  answered, and what it and the printer said. It leaves out your email, keys,
  serial numbers and file names.
- **myGMRS repeaters are back.** The site no longer sends frequencies, so the
  app works them out from the channel name. It also reads every page of a long
  list, and says when some could not be read.
- **Android: refusing Bluetooth for good is no longer a dead end.** The app says
  Android will not ask again and opens its settings.
- **The USB tab lists only USB cables**, not a computer's built-in ports.
- **Better names in the scan lists.** A device's own maker is named, not Apple,
  when it only borrows iBeacon. Weak guesses no longer outrank good ones. Matter,
  HomeKit and Home Assistant devices on Wi-Fi say what they are.
- **A mistyped Home Assistant address says what is wrong with it.**
- **Screen readers name more buttons and colours.**
- **Spec packs open faster**, and say when they replace a built-in spec.
- **Ember mugs are not asked to pair just by being opened.** The app read the
  mug's protected key by itself, which could drop the connection. It now reads
  it only when you ask.
- **A plain weather sensor is no longer called a Xiaomi thermometer**, nor a
  plain key finder an iTag, just for using the same standard Bluetooth service.
- **Pill box alarms stay as the app shows them.** The raw commands could change
  an alarm without the alarm list knowing, so it still said "Sent". And a change
  made while another was being sent is no longer lost if the link drops.
- **A pill box's clock is set every time it connects**, as its maker's app
  does, so a box whose battery ran flat no longer rings at the wrong time until
  you edit an alarm. A box whose model the app cannot tell has no alarm list:
  writing six alarms would leave a seven-alarm box ringing an old seventh.
- **Opening a Bluetooth printer no longer pairs with it.** It is checked by
  itself only when it is paired already; otherwise Pair & verify waits for you.
- **Stopping a UV print is one tap**, without a "Stop printing?" question.
- **Copied tokens and passwords leave the clipboard after a minute**, or when
  you leave the export screen, unless you have copied something else since.
- **Sign-in to eufyMake no longer fails on an address with a port number.**
- **Service reports leave out serial numbers, MAC addresses and UUIDs** found
  in what a Wi-Fi device answered.
- **A Bluetooth printer that stops taking data no longer hangs the app** on
  Android, and on Linux a long label gets the whole job's time, not 15 seconds.
- **Other fixes.** Forgetting a Casambi network asks first. Signing in to a
  second eufyMake account no longer mixes it with the first. Inverting a height
  map leaves its transparent parts flat. A mistyped object height stops a UV
  print from using the last one.

- **Wi-Fi fans, purifiers and on/off sensors show their state.** Some showed
  "State unknown" even after the device had answered.
- **Wi-Fi lights and purifiers no longer miss each other's replies.** On some
  systems two conversations could be given the same network port, so a working
  device could look unreachable.
- **A pill box is no longer taken for a thermometer or an LED panel.** Some
  service ids are used by many unrelated devices. A spec can now say it needs
  the device's name as well, and the app honours that.
- **The Johnson LDM330 laser meter shows distances and stays connected.** The
  app never answered the meter when it asked whether anyone was listening, and
  could not read the measurements it sent.
- **Send report says plainly what happened.** It goes to our server first and
  tells you when it arrived. Your mail app comes up only if that failed, after
  a message saying why; before, it opened every time.
- **Send report no longer loses some reports.** Our server turned away a
  radio's "blank memory" report, and a note with pasted Windows line breaks or
  an emoji right at the length limit, leaving only the email.
- **A radio opened up for MARS, CAP or emergency use stays open.** "Widen its
  transmit limits" and restoring a backup could each close one again, whether
  this app had opened it or something else. Both now keep whichever limits are
  wider. A restore asks before a copy opens the radio up any further, and when
  it cannot read the limits to compare them. If an earlier version closed yours,
  "Put back its original transmit limits" opens it again. That version kept them
  for the first radio of each model only: for another, restore a backup from
  before then and use its limits. The app cannot see this setting on the
  Bluetooth models, so check it there after a restore.
- **"Put back its original transmit limits" no longer takes two radios for
  one.** Radios do not tell the app which one they are, so it remembered one set
  of limits for each model, and a second radio could be given the first one's.
  It keeps every set now, asks which is this radio's, and leaves alone a radio
  that is not as this app left it.
- **A radio's backups are never deleted.** Only the newest ten and the oldest of
  each model were kept, so the one copy of what a second radio came with could
  go. A copy that is blank where the settings should be is no longer written to
  a radio, which would erase them. Demo mode had saved copies like that among
  the real ones.
- What a radio is doing, and how it went, stays on the screen. It was above the
  buttons that start it, out of sight on a phone.
- **A Wi-Fi device that refuses, or is not there, says so.** An unplugged plug
  "did not accept that", an unplugged LIFX light showed itself switching on, and
  a Kasa device's refusals were counted as done. The message now says which it
  was, names iOS's Local Network switch where that can be the cause, and stays
  in sight however far down the screen you are.
- **Groups send a Kasa device only what its model can do.** They offered
  brightness on a plug, and sent a power strip a plug's command. A strip is now
  switched outlet by outlet.
- **A Bluetooth device opens as what the list called it.** About a third of the
  types the list could tell without hearing a name opened with no controls, and
  a QuietCool attic fan opened as a grow light. A Braun Silk-expert is no longer
  listed as an Oral-B toothbrush.
- **"Last update sent" now means Home Assistant kept it.** It answers politely
  even when it has forgotten this app or refused a reading, and the app took
  that for success. The Home Assistant screen now says which it was. A reading
  that did not get through is tried again by itself, one bad reading no longer
  holds up the others, and if this app was removed there, it says so.
- **Home Assistant charts readings over the long term**, for what goes up and
  down such as temperature, humidity and voltage. Batteries are listed under
  Diagnostic.
- **Home Assistant is sent readings, and not the rest of the packet.** Headers,
  checksums and, for a few devices, key material became sensors of their own.
  Those already in Home Assistant stay there until you delete them.
- A phone or computer whose keychain cannot be opened no longer loses the
  repeater sources screen, or blames the Hue bridge for it.
- **App Store Connect no longer objects to a missing location purpose string**
  (ITMS-90683, on 0.0.4). A library the app uses for "Suggest channels near me"
  could also ask for your location in the background. The app never did, and
  that code is now left out of the iPhone build altogether.
- **Saving an exported print file to Photos no longer closes the app** on an
  iPhone or iPad. "Save Image" in the share sheet had no permission text.
- **On Android, a file shared to the app is read only when the sharing app
  hands it over.** A share that named a file path instead is now refused.

## [0.0.4] - 2026-12-22

### Added

- **Sign in to a Roomba with your iRobot account.** Adopting a robot vacuum
  used to mean finding its local password by hand; now you can pick the
  account route instead, sign in once, and the app reads the password for you
  and lists the robots on the account. Your iRobot credentials go to iRobot to
  do this and are not stored; typing the robot's details in by hand still
  works for anyone who would rather not sign in.
- **Sign in to a eufyMake (AnkerMake) printer with your account**, from a new
  item in the settings menu. Sign in once and the app reads each printer's
  keys and keeps them on the device. It uses the same sign-in form as the
  iRobot route. Your account password is sealed with
  the printer maker's own key and sent once to sign in; it is never stored.
  Accounts with two-factor sign-in turned on are not supported yet: the app
  says so rather than hanging.
- **See and care for a eufyMake E1 UV printer.** Once you have signed in, the
  UV print studio appears in the settings menu with your E1 in it: what it is
  doing and how far along it is, its inks and when they expire, its waste ink,
  which bed is on, and its cleanings, white ink recovery and test pattern.
  Lay out artwork with relief and save the files to print from eufyMake's own
  software; the app cannot send it prints yet. For now it is controlled through
  eufyMake's cloud, and only while you have it on screen. When that cloud is
  away the app looks for the printer on your own network and tells you if it
  is there, but cannot control it that way yet. The keys for that are saved
  when you sign in, so sign in while the cloud works.
- **Export your tokens and passwords**, from a new item in the settings menu,
  so you can move to another service or keep your own backup. The screen shows
  everything the app has stored — device sign-ins, a Home Assistant token, a
  radio token and the rest — grouped by what they belong to, with a copy
  button on each. You can copy it all as JSON, or write it to a file and hand
  it to the share sheet. It is all plaintext secrets, so the screen says as
  much, and the file it writes is a scratch copy that is swept the moment you
  leave.
- **The app runs on Windows and macOS desktops**, for when you need it beside
  something else on that machine. Android, iOS and Linux remain the main
  targets; these two are built and launch-tested but not released. On a Mac
  Bluetooth, Wi-Fi devices and USB radio cables all work; a development
  build does not remember sign-ins such as a Home Assistant token. On
  Windows, devices on your Wi-Fi network and USB radio programming cables
  work; **Bluetooth devices do not yet**, and the Nearby tab says so rather
  than scanning.

### Fixed

- **The Mac build starts again.** Development builds asked macOS for a
  keychain permission their signature was not allowed to claim, and the
  system closed the app before its window appeared.
- iOS: `ITSAppUsesNonExemptEncryption` is now `false`. With `true` and no
  compliance code App Store Connect rejected the 0.0.3 upload.
- Release tooling: the iOS release no longer regenerates FRB bindings in its
  worktree, asks Apple to validate the IPA before the tag is pushed, prefers a
  registered iPhone, and helps with the API key, profile name and App Store
  version number.
- **Find device no longer offers SwitchBot's `find_device` as a one-tap
  button.** The catalogue marks it advanced: on a Bot it presses and holds the
  arm. A command the spec marks advanced is never a find action now.
- Linux: readings a device splits across several notifications (Gocycle)
  decode again when more than one card shows that characteristic. Each card
  was handed its own copy of every packet, so the packets were reassembled
  once per card and never made a whole frame.
- A characteristic UUID repeated under two services no longer has one
  service's packets disturb the other's reassembly, and a spec that fails to
  parse for a connection's notifications is tried again on the next packet.
- `scripts/update-specs.sh` refuses a refresh whose spec index upstream has not
  rebuilt yet, before it merges anything. It used to merge first and complain
  after, and said nothing when a spec had only been edited.
- Release tooling: the "only generated bindings differ" hint also recognises
  staged changes and `rust/src/frb_generated.rs`; the store screenshot run
  clears the simulator's 9:41 status bar even when it fails; and the iOS
  device pick ignores expired development profiles.
- A Wi-Fi control bound to a command its spec marks advanced is no longer
  drawn as a one-tap control, matching Bluetooth.
- Any Tuya device on the network is no longer named a BlissLights Sky Lite
  Evolve; a spec that narrows a shared LAN beacon by its product key now
  claims only beacons that carry it, and the generic Tuya entry steps aside
  for it.
- A Bluetooth device is no longer matched to a spec on the GAP, GATT, Device
  Information or Battery service alone (any device with a battery service
  came back as a HYDRAO shower head after connecting).
- Gocycle: a stray frame header no longer holds back the dash data behind it.
- iBBQ thermometers: a notification that ends partway through a probe's
  reading is rejected instead of shown as a temperature.

## [0.0.3] - 2026-12-18

### Added

- **The device catalogue is refreshed**, with 38 more devices described,
  among them EcoFlow and DJI power stations, Neato Botvac, Matic, Anki Cozmo,
  Slingbox, Awair and the Oura and Galaxy rings. How much of each device the
  app can control depends on its spec.

### Changed

- **Starting heat takes a deliberate step.** The catalogue now marks the Anova
  Precision Cooker's start and Hotwired heated gear's heat level as advanced,
  so they moved from one-tap controls to the command list, which shows the
  warning first. Stopping the cooker and turning the heat off stay one tap.

### Fixed

- **Roomba: signing in with an iRobot account works again.** iRobot's
  endpoint directory keeps the API base under
  `deployments[current_deployment]` and names Gigya by its bare data-centre
  domain. The app looked for a top-level `httpBase` and so failed every
  sign-in; it also would have sent the login to `us1.gigya.com` rather than
  `accounts.us1.gigya.com`. The test fixture now has the live reply's shape.
- **Roomba: the HOME-button password is read by the reply's declared
  length.** A reply cut short is retried instead of being stored as a
  truncated password, and bytes after the declared length are ignored. A
  reply that does not start with `0xf0` is refused. A padded "cannot
  disclose" answer now points to the account route, not another button
  hold.
- **Roomba: a press after the robot hangs up reconnects.** The robot drops
  this app whenever the iRobot app or Home Assistant takes its one client
  slot. Before, every button press failed with "Not connected" until the
  screen was refreshed. Dock also waits a second between its stop and its
  dock.
- **Roomba: the first state push is no longer lost.** The robot sends state
  as soon as it accepts the login. A push in the same read as that
  acceptance arrived before the app was listening, so the battery level
  could stay blank.
- **Roomba: a denied iOS Local Network permission says so** and offers
  Settings. It used to read as an unsupported 2025 robot model.
- **MQTT: a reconnect no longer inherits half a packet from the dropped
  connection**, which made the next login time out with "close the iRobot
  app". Two overlapping connects share one socket. A subscription the broker
  refuses is reported instead of waited on forever, and a malformed packet
  no longer discards the good packets read just before it.
- **QardioArm gets the blood-pressure panel.** Its records are read as the
  spec lays them out (each flag bit named, the optional timestamp, pulse,
  user and status following in flag order), and a record streamed while the
  cuff inflates is no reading rather than a decode failure. Tested against
  the spec's worked examples; not run on hardware.

## [0.0.2] - 2026-11-16

### Added

- **The release scripts drive both stores' APIs.** With a Google Play service
  account, `release-android.sh` uploads the bundle to Internal testing and
  promotes the tested versionCode to Production as a staged rollout
  (`scripts/play_publish.py`). With the App Store Connect key `altool` already
  uploads with, `release-apple.sh` waits for processing, adds the build to
  TestFlight, selects it on the version, sets What's New, submits for review
  and releases (`scripts/asc_api.py`). Every step falls back to the Play
  Console or App Store Connect instructions when it is not set up or refused.
- **Store artifacts can be built in GitHub Actions.** `--ci-build` dispatches
  `.github/workflows/release-build.yml`, which signs from repository secrets
  and attests build provenance; the script downloads the artifact and checks
  its hash and attestation before its own checks.
- **The release AAB's contents are checked** (`scripts/verify_aab.py`): the
  Rust core in every ABI, 16 KB page alignment of every 64-bit library, the
  merged manifest's package and permissions, and versionCode/versionName. CI
  builds and checks a release bundle on every PR.
- **One release, two machines.** The release record is shared through a
  draft GitHub Release (`release-record-X.Y.Z`, never published), so the
  Android and iOS halves see each other's progress. `--status` prints it.
- Store "What's new" text is generated from this file as plain text and
  checked against each store's limit.

### Changed

- **The phone preflight acts on nothing physical** (no printing suite, no
  connection to the strongest nearby BLE peripheral), and can be skipped with
  `--skip-device-tests` or at its prompt. The host suites CI already ran on
  the release commit are no longer rerun unless asked (`--host-tests`).
- A re-run of the same commit skips everything already done with one answer,
  and remembers the phone-runner arguments.
- **The release version bump goes straight onto main.** The guided release
  scripts now push the "Release X.Y.Z" commit (pubspec.yaml's version and the
  dated CHANGELOG section) directly to `main` instead of opening a PR and
  waiting for it to merge, then carry on with that version. Such a commit
  needs no CI run of its own: the CI gate checks the green run of the commit
  under it, as long as the release commit changes only the version line and
  CHANGELOG.md. If `main` refuses the push, the scripts open the PR as before.

### Fixed

- `release-android.sh` no longer prints "Stopped by an unexpected failure" for
  runs that carry on fine.
- Play releases that give no user anything newer (a versionCode the track
  already serves, or one below it) are recognised before Play Console refuses
  them.

## [0.0.1] - 2026-11-14

### Added

- **The guided release scripts prepare the version bump themselves.**
  `./scripts/release-android.sh --new-tag 0.2.0` (or `release-apple.sh`, or
  answering "release a new version" when asked) sets `pubspec.yaml`'s version
  and moves CHANGELOG.md's Unreleased entries under a dated `[0.2.0]` heading
  on a `release/v0.2.0` branch off `origin/main`. It shows the diff, offers
  `$EDITOR` for the notes, then pushes the branch and opens the PR. Once that
  PR merges, the same run tags and builds 0.2.0. It also offers this whenever
  `origin/main` is not ready to tag, instead of only listing what to do by
  hand. It refuses a version that is not above every tag, and an empty
  Unreleased section.

### Changed

- **A release after a release no longer stops at "tags are never reused".**
  When `origin/main`'s pubspec version is already tagged on an earlier
  commit, the guided release scripts pick the next version themselves and
  prepare its release commit and PR (pubspec.yaml bump and CHANGELOG.md cut)
  without asking first. The version is the next patch after the highest tag
  (0.0.0 → 0.0.1); `--new-tag X.Y.Z` still picks a minor or major by hand.

## [0.0.0] - 2026-11-13

### Added

- **Every device's pairing answer, on both transports.** The refreshed
  catalogue gives every spec a `device.pairing` block: on Bluetooth whether
  the device pairs or bonds, on Wi-Fi how a client gets authorised (an
  on-screen code, a link button, or an open API whose only gate is the
  network). The setup page and its printout gain a Pairing section that
  covers whether to pair at all, the code and where to find it, how to open
  the pairing window and how long it stays open, one-phone-at-a-time limits
  and how to recover from them, and how to make the device forget a phone. A
  spec with a pairing block and no setup block now gets that page too, so a
  failed Wi-Fi connect's "How to connect" says, for example, that a TV wants
  the code on its screen. The Bluetooth pairing guide also lists devices whose
  only instructions are a pairing-mode button. Procedures show their hold
  time and press count, and say when nobody has tried them on real hardware.
- **Device screens audited for small phones and large text.** The channel
  plan's actions fold into a menu on narrow screens, and the connected
  header's buttons stack when large text needs the room. Swatches and drag
  handles have 48 dp touch targets, secondary text is full contrast, and
  characteristic properties are spelled out (Read/Write/Notify). Bulk channel
  deletes ask first. A light whose state is unknown is no longer drawn as off.
  A BLE device that no spec matched says why it shows raw services.
- **LED space Wi-Fi panels over UDP (`popled_json`).** Joined to a panel's
  "YS…" hotspot, a scan now sends the spec's dev_info probe to
  255.255.255.255:9090 (built by the core's frame builder, which reproduces the
  bytes the spec prints) and adopts the panel that answers, named by its id.
  Its light gets power and brightness (1-15), each frame acknowledged, in the
  spec's datagrams: a u16-LE length ahead of the frame, 180-byte pieces 5 ms
  apart, the sequence starting at 1. The device screen offers the spec's
  join-the-hotspot notes. Tested against a fake panel; not run on hardware.
- **Pictures and pride mode on LED space panels, untested over Wi-Fi.** The
  image editor and group pride mode (every flag, alternating) send the GIF
  upload a Bluetooth AUTOBABA backpack accepted, carried over the UDP link
  above. This is NOT the format the spec states (a zlib-compressed BMP inside
  a `pkts_program` program whose layout it never gives), and no Wi-Fi panel has
  been seen to take it; SPECS_TO_FIX.md says what would settle it.
- **Even Realities G1 glasses take pictures.** The image editor sends a
  576x136 one-bit BMP to the connected temple as the spec's 0x15 chunks, then
  0x20 and the big-endian CRC-32 that shows it, waiting for each reply. Each
  temple is its own Bluetooth device and draws only what it is sent, so the
  other lens needs its own send (or both temples in a group). Built from the
  spec and tested against its vectors; not run on hardware.
- **Brother P-touch Cube printing over Bluetooth Classic (Linux).** The label
  composer prints to a saved PT-P300BT, PT-P710BT or PT-P910BT as one PT
  raster job over its SPP socket, sized for that model's head and the tape it
  reports, and reads the printer's status pushes for the outcome. A family
  spec's print surface is now chosen by variant rather than taken from its
  first entry. Built from the spec and tested against its vectors; not run on
  hardware.
- **Philips Wi-Fi air purifiers over encrypted CoAP (`philips_air_coap`).**
  Power, mode, fan speed, child lock, display, timer and target humidity, plus
  PM2.5, allergen index, humidity, temperature and filter life, for the three
  key sets the spec describes. A small RFC 7252 codec carries the spec's
  envelope over UDP 5683. Every write starts from a fresh sync and goes under
  the next counter; a counter at FFFFFFFF is not wrapped, and a refused write
  is reported, not retried, because the spec does not know how a device treats
  either. Tested against the spec's envelope vectors and a fake purifier; not
  run on hardware.
- **Apple AirPort base stations, read-only (`apple_acp`).** Name, model,
  firmware, uptime and Wi-Fi network name over ACP on TCP 5009, after SRP-6a
  with the base station password and inside the AES-128-CTR session. Read on
  request; the password is not stored. Nothing that writes a setting or
  restarts the base station can be sent, and legacy mode, which carries the
  password in a reversible header key, is not implemented. The spec's example
  frames reproduce; SRP's arithmetic is checked against RFC 5054 and the
  session keys against RFC 6070 and the spec's example, but the M1/M2 step has
  no published vector. Tested against a fake base station; not run on
  hardware.
- **Enel X JuiceBox chargers, read-only and listen-only (`juicenet_udp`).**
  Once the charger's stream is pointed at the phone, its status lines are
  heard and read: charging state, current, voltage, power, session and
  lifetime energy, temperature, frequency, rating and the limits it reports.
  The phone never replies, so it never sends the CMD line that sets the
  charging current; both current-limit commands stay listed and refused.
  Plaintext only: the encrypted `v09e` / `v08` protocol is recognised and
  said to be undecodable. The hash reproduces the spec's vectors; tested
  against a fake charger, not run on hardware.
- **Fisher-Price Lumalou night light and sound machine (`mattel_mpid`).** The
  unit's encrypted session (P-256 key agreement, the 100-round key stretch,
  AES-128-CTR frames with their CRCs) runs underneath the ordinary cards: the
  night light's ten presets and brightness, sounds, volume, timers, the sleep
  trainer, naps and routines. Group pride mode puts the light on its rainbow
  preset. Commands with schedule or playlist arguments stay in the command
  list unsent (they take byte strings), the clock prescaler stays behind its
  advanced confirmation, and the pairing-complete message and the DFU service
  cannot be sent at all. Single-value replies are not decoded, as their layout
  is unknown. Tested against the spec's vectors and a fake unit; not run on
  hardware.
- **PAX 3 and PAX Era, read-only (`pax_ofb`).** Temperature and battery,
  read with the per-device key the spec derives from the unit's serial and
  decrypted from AES-128-OFB. The only frame sent is the status request; the
  heater set point and the lock stay listed and refused, and an Era Pro is
  not connected to, since its encryption is not stated. No captured frame
  exists, so the cipher is pinned against independent computations; not run
  on hardware.
- **INMOTION V2 electric unicycles, read-only telemetry (`inmotion_euc`).**
  Model, speed, battery, voltage, current, trip, the speed limit the wheel is
  enforcing, temperatures and odometer, from the V11, V12, V13 and V14-family
  layouts the spec states (a V11's layout chosen by its main-board version,
  fields the spec marks unsure left out). Only the four read requests can be
  built: the headlight, sounds, lock, ride modes, calibration, transport mode
  and power-off stay listed and refused, because what a wheel does with a
  write while ridden is not known. Legacy wheels (V5, V8, V10, Glide 3) are
  not read yet. Tested against the spec's frames; not run on hardware.
- **Spec `format_match`, `mask` and role bindings with `values`.** A
  characteristic that carries several kinds of frame decodes only the one its
  `format` describes and cards keep their last state across the rest; packed
  bit fields decode by their mask; and a role bound as `{command, values}`
  sends those values. Group commands now skip vehicles as they skip locks.
- **Vevor VT256 / HT-W01 thermal camera settings (`ht_w01_command`).** With
  the phone joined to the camera's own Wi-Fi, palette, measuring range and
  emissivity are read and set, and the shutter refreshed, over the 0xFB-framed
  TCP channel on port 8080. The configuration reset is not sendable: the spec
  cannot say what it clears. Restart, Wi-Fi channel and distance are not
  offered either: the first two drop the camera's network, and the distance
  unit is unknown. Reply values are read only in the `[parameter, value]` shape
  the spec does not confirm, and the thermal stream is not decoded because its
  layout is not recovered. The frames match the spec's literal ones; tested
  against a fake camera, not run on hardware.
- **Health readings are kept on the phone.** Pulse-oximeter sessions and
  blood-pressure readings a device hands over are saved per device in the
  app's own storage and shown again on the next connection, with a "Clear
  saved" control on the panel. Nothing is sent anywhere and they are never
  part of a device report. A live oximeter draws its SpO₂ and pulse for the
  session in progress, and each run of ten samples or more is kept as a
  session (when, and the least, most and average of each), listed under
  "Earlier sessions"; the per-second samples themselves are not kept.

- **Yeelight lights over the LAN (`yeelight_lan`).** The cube lamp's spec now
  drives power, brightness, colour and colour temperature over JSON lines on
  TCP 55443, reads state back, and paints a module's rows on a unit that lists
  `set_segment_rgb`. A failed connection names the LAN Control toggle and offers
  the spec's setup notes. Built from the spec and tested against a fake lamp;
  not run on hardware.
- **Legacy LimitlessLED / Mi-Light bridges (`limitlessled_legacy_8899`).** A
  bridge matched to its spec gets power,
  brightness, colour and zone selection, as paced repeats over UDP 8899. The
  protocol is write-only, so the card says what was sent rather than what
  happened. Built from the spec and tested against a fake bridge; not run on
  hardware.
- **Pride mode reaches Yeelight and LimitlessLED lights**, and their cards get
  colour swatches: packed `rgb` for one, the hue byte for the other.
- **Big Ass Fans SenseME discovery.** The scan reads the `field:N` identity its
  reply is described in, so a fan on legacy firmware is found and named. Tested
  against a fake responder; not run on hardware.
- **SolarEdge inverters over Modbus TCP, read-only (`modbus_tcp_sunspec`).**
  AC and DC power, lifetime energy, heat-sink temperature, operating state and
  meter 1 power, read with function 03 only. Meter power is shown as a magnitude
  because no source says which sign means export. The spec's power-control
  writes stay listed and refused. Not verified against hardware.
- **Yummly T1 + P1 thermometers, read-only (`yummly_xw2_tlv`).** Probe core and
  body temperature and battery bars, with a reading pinned at its limit flagged
  as one. The firmware-update request cannot be sent, and the T3 + P3 generation,
  which nobody has run, is not connected to. Not verified against hardware.
- **AC Infinity UIS controllers, read-only (`acinfinity_a5`).** Climate and port
  state from the status stream, plus stored levels through the `get_model_data`
  read. Every port write and settings bundle stays listed and refused, because
  ports switch mains equipment such as heaters. Not verified against hardware.
- **AC Infinity ports 5-8, the UIS power strip and pre-revision-5 controllers,
  read-only.** The advertisement's device type and protocol revision now pick
  the status layout, as the spec says to. Eight-port controllers show ports 5-8
  by the layout the spec infers for them; power strips show outlets (numbered by
  record position, which one source disputes) and their sensor records; and
  controllers below revision 5 show climate, level and mode, but no output or
  fault state, which that layout does not state. Each screen says which of these
  rests on an uncaptured layout. The spec prints no frame for any of them, so
  the tests use frames built from its stated layouts. Stored levels are still
  read only from the multi-port controller layout, and no write became
  sendable. Single-port and AI-series controllers, and the strip's original
  header form, stay refused. Not verified against hardware.
- **Yummly T3 + P3 (XW3) notification decoders.** Core, body and tip
  temperatures, dock and probe battery, and the dock's replies, decoded by the
  spec's stated layout. Nobody known to the spec has run an XW3 and the spec
  prints no XW3 frame, so the tests use frames built from that layout. The app
  still does not connect to a T3, and nothing that writes to one exists. Not
  verified against hardware.
- **Hörmann BiSecur gateways, read-only (`bisecur_mcp`).** Door position and
  status, read on request with a gateway user's name and password. The password
  is not stored, and the screen says it crosses the network unencrypted. The
  impulse that moves a door cannot be sent: it stays listed and refused. Not
  verified against hardware.
- **Static-key AES commands.** iDeal LED strings and trees, the Shining Mask,
  Shining Glasses and Magic Display take commands now: each is encrypted with
  the AES-128-ECB key its spec states, so their light cards and group controls
  work, colour included on iDeal LED. Derived keys (PAX, NIU) stay refused.
  Written from the specs; not yet run against hardware.
- **SEEBlue envelope.** LEDGlow and Seeblue motorcycle lights take commands in
  their `seeblue_envelope` framing. The vendor app's post-connect handshake is
  not sent, because the spec declares no command for it and does not know
  whether firmware requires it. Not yet run against hardware.
- **MXW01 printing (`cat_printer_mxw01`).** The newer cat-shaped printer is
  offered as a printer: 1-bit images, with the spec's status check, print
  request and print-complete wait. Not yet run against hardware.
- **Pride mode for groups.** One button: displays show pride flags, each
  starting from a different one and cycling by themselves where the panel can
  hold an animation, and lights take the rainbow — along the string where it
  has an addressable canvas or a rainbow effect, one colour per light
  otherwise. Printers, locks and one-colour panels sit it out.
- **LOY SPACE / popled panels (`popled_json`).** Backpacks and bags now take
  pictures and brightness: images upload as GIFs into the panel's own program
  slot, so they keep playing after the app disconnects, and the canvas opens at
  the size the panel says it is. Verified on a real 64x64 backpack.

- **A SmartThings household with Home Assistant is pointed at LocalThings.**
  When the Wi-Fi scan sees a SmartThings advertisement (`_smartthings._tcp`
  or `_smartthings-hedge._tcp`) and a Home Assistant, either connected in
  settings or announcing `_home-assistant._tcp` on the LAN, a card recommends
  [LocalThings](https://github.com/mbillow/localthings), the Home Assistant
  integration that runs Samsung appliances locally with no Samsung account.
  With Home Assistant connected, the app asks it over `GET /api/components`
  whether `localthings` is loaded. Loaded: it offers the instance's own
  `/_my_redirect/config_flow_start?domain=localthings` to add an appliance.
  Not loaded: the HACS install and that same add flow, since a LocalThings
  installed but with no appliance yet is not loaded either. The scan now asks for `_home-assistant._tcp` by name, and the
  hub's details sheet explains why the hub is identify-only and links
  LocalThings. `HaApiClient` gains `loadedComponents`.

- **"Oh hey — unexpected services / response": tell us when a device
  outgrows its spec.** After a device matches a spec, the app compares what
  the device exposes with what the spec declares. Over Bluetooth that is
  GATT services, apart from GAP, GATT and Device Information. Over Wi-Fi it
  is mDNS types, apart from generic ones like `_http._tcp`, and SSDP
  targets, apart from `upnp:rootdevice` and per-unit `uuid:` targets.
  Responses count too: a Bluetooth value the spec's format rejects, a Wi-Fi
  state reply in which no field maps to an entity, or a value outside an
  entity's options. The code that reads a device's answer records each
  failure, and recording sends nothing. When anything turns up, a
  dismissible banner titled for what was found appears on the Bluetooth,
  Wi-Fi, label-printer or hub device screen. **Send report** posts the
  report to `svc-reports.liberatedbread.com` and, at the same time, opens
  the mail app with the same report addressed to
  `svc-reports@liberatedbread.com`. **Email only** skips the server, and
  **What's sent?** shows the exact JSON first. A report names the spec, the
  unexpected services and their characteristics, the responses, the app
  version and the platform. A response carries a Wi-Fi reply's key names
  (identifier-like segments redacted) but never their values, or up to 32
  bytes of the Bluetooth value that would not decode. A report never carries
  a Bluetooth or IP address, a hostname, TXT records or a Wi-Fi device's
  instance name. Each finding the user sent or dismissed stays hidden, and
  the banner returns only for new ones. **Radios** get the same banner on
  their programming screen when a session fails because the radio answered
  in a way its profile does not expect: an ident no profile knows, a refused
  session, a malformed read reply, a refused write, a read-back that differs,
  or a short image. That report names the programming profile and what the
  radio answered (the ident, a reply header, an acknowledgement byte, a
  block address), never the radio's id, name or memory. Timeouts and
  dropped links are not offered; they are usually the cable or the range.
  **Add details** opens an optional box whose text travels with the report
  as `user_note`. Nothing is sent without a tap, and mock mode sends nothing
  at all. The iOS privacy manifest declares the report as user-initiated
  Other Diagnostic Data, and the note as Customer Support.

- **Orba 2 and Mousr join the local BLE catalogue.** Orba 2's SysEx
  configuration and transport commands are packetized as complete BLE-MIDI
  messages, with CRC-16, LSB-first 7-bit packing and ordered multi-write plans
  for long messages. Mousr's 15-byte commands include fixed STOP/CHIRP and
  guarded movement controls. New `float32` fields and parameters preserve
  fractional values and their declared byte order, also making Hot Wheels id's
  speed reading numeric instead of a hex blob; its physical unit remains
  explicitly unclaimed. The corresponding Hot Wheels MPID/OTA documentation
  and the Wilson, Lattis, Sleep Number, Eye-Fi, Car Thing and Dreem research
  notes now carry their new findings and evidence limits.

- **Linux: peripherals that bluetoothd cannot enumerate now work.** BlueZ
  opens every GATT connection with a Server Supported Features (0x2B3A)
  probe some firmware — the Johnson LDM330 laser meter, for one — answers
  with silence, then drops the link after its 30 s timeout with no services
  found. On Linux, flutter_blue_plus now runs over a routing backend
  (`lib/services/direct_att/`) that recognises that stall mid-discovery,
  takes the device over on its own ATT channel (an L2CAP socket on CID 4
  that never sends the probe), answers the waiting discovery with the real
  table, and remembers the device so later connections skip the wait. The
  cut-over is below flutter_blue_plus, so RealBleService and every screen
  run the same code as on iOS and Android; the direct backend is a generic
  GATT client (long reads/writes, notifications and indications, encryption
  on demand, Service Changed), not a driver for one device.
  A device whose spec marks it BlueZ-incompatible (the catalogue's new
  `device.host_compatibility`) goes direct from its first connection, with no
  stall at all. `LB_DIRECT_ATT=<mac>` routes a device direct from the start;
  `LB_DIRECT_ATT=off` leaves the stock BlueZ backend in place (without the
  two Linux fixes below either). Linux only, and built to be deleted
  when BlueZ changes — see docs/LINUX_DIRECT_ATT.md.
- **Baofeng handhelds are devices the app programs.** A Radio tab plans
  channels with or without a radio in the room: pick a model, and *Suggest
  channels near me* gathers the nationwide presets (FRS, GMRS, MURS, the
  calling frequencies, the NOAA weather channels) and repeaters from
  RepeaterBook and myGMRS, filtered to what that radio can use where you are;
  a plan exports as a CSV that CHIRP opens. A radio in Bluetooth range shows
  up in Nearby under its advertised name and opens its own screen — identify,
  read and back up, write a plan, restore a backup — and every write reads the
  radio first and puts that copy on disk before a byte is sent. One transport
  per family: the UV-17Pro family (UV-5R Mini, UV-5G Mini, UV-32) over the
  radio's own Bluetooth; the UV-5R family (UV-5R, UV-82, UV-82HP, GT-5R,
  BF-F8HP, AR-152) over a USB programming cable from a new USB tab — Android
  through its USB host stack, Linux and macOS through the `serialport` crate,
  the one transport that lives in the Rust core. iOS has no route to a cable,
  and the tab says so. The UV-82HP (three power levels) is its own model: a
  cable session checks the radio's firmware string and refuses one that is
  not the chosen model — a UV-82HP picked as a UV-5R/UV-82, or the reverse —
  before a byte is read or written, so a power level never lands on the
  wrong index. A firmware string CHIRP lists under both models (N5R2) may be
  either. A restore is checked too; a UV-82HP backup saved while the radio
  was picked as a UV-5R is offered under the UV-82HP, so it can still go
  back. The UV-5R family's transmit limits can be widened and put back,
  shown as unverified. The app now asks for location while in use (for the
  repeater lookup) and declares the optional USB-host feature on Android.
- **Every build says which commit it is.** `scripts/release.sh android|ios`
  builds the store artefact with a clock-derived build number and stamps it
  with `git describe` (`v0.1.0`, `v0.1.0-3-g1a2b3c4`, `-dirty`); the ad-hoc
  TestFlight workflow carries the same stamp. Diagnostics shows it at the top
  and every copied bug report leads with it, and the version the app reports
  to Home Assistant and in its User-Agent is now that stamp — `dev build` for
  anything not built through the script, where it used to say `0.1.0`. The
  script refuses an untagged HEAD, a dirty tree (`LB_RELEASE_UNTAGGED=1` /
  `LB_RELEASE_DIRTY=1` override those for throwaway builds) and any untracked
  or ignored file under the bundled spec directories, which would ship
  unrecorded. docs/RELEASE.md is the runbook.

### Security

- **A spec cannot file one device's credential under another device's key.**
  The generic credential store keys values `credential.<identity>.<name>`
  and tells devices apart by the name being one dotless segment, but the
  only check was an assert, which release builds compile out. There, a pack
  naming a credential `local.serial` for `host:bulb` stored it under the
  very key `host:bulb.local` keeps its `serial` in: the token was never
  found again (the TV re-paired on every open), forgetting `host:bulb` left
  it in the keychain, and `host:bulb.local` was handed it. A dotted or empty
  credential name is now refused in every build, for saves, reads and
  deletes alike; the credentials card shows the reason and a pairing logs it.

- **A spec's HTTP command can no longer be aimed at another host.** A
  command's `path` was resolved as a full URL reference against the device's
  address, so a path such as `https://attacker.example/key_command/` or
  `//203.0.113.7/steal` sent the request there instead, with the spec's
  declared headers attached. A spec-pack copy of the Vizio SmartCast spec
  with one path swapped would have sent every key press, its stored `AUTH`
  token included, to that host. The spec-pack security floor compares
  scheme and TLS posture, not paths. The Rust renderer now refuses a command
  path, a `path_fallback`, an `http_endpoints` path or a bare state path
  that opens with a URI scheme or with two slashes. The Dart sender refuses
  any resolved URL whose scheme, host or port is not the device's, with a
  message saying the command was not sent. Nothing in the vendored catalogue
  is written that way: all 297 HTTP command paths and 348 endpoint paths
  are device-relative, and a vendored test now pins that.

- **A device's mDNS TXT address must be a LAN address.** The scan placed a
  device at the `ip=` (or `address=`, `ipv4=`, ...) its TXT record
  advertised, and accepted any IP literal. It was the one self-reported
  address not held to the LAN rule every other one follows (R-024), so a
  TXT record could put a public host on the device list, and an IPv6 literal
  broke the HTTP sender with a bare FormatException. A TXT address is now
  used only when it is an IPv4 literal on the local network: private,
  link-local or loopback.

- **A spec's camera URL is fetched only from the device.** The camera card
  filled `{address}` into the spec's snapshot and keepalive URLs and fetched
  the result as written. A template that left `{address}` out, or put it
  outside the host (`http://{address}.evil.example/`), polled another host up
  to five times a second and held a WebSocket open there while the card was
  on screen. Both URLs are now checked once, before anything is opened. If
  either names any host but the device's, the feed does not start, and the
  camera card says why at once instead of reporting 15 s later that the
  camera isn't responding.

- **A string value can no longer inject members into an MQTT JSON payload.**
  A literal MQTT `body` was filled by plain substitution, so a string value
  containing a quote closed its JSON string and wrote members of its own.
  For a Sengled bulb, whose payload is a JSON array carrying the stored MAC,
  that meant extra fields in the bulb's command. A body that is JSON (it
  opens with `[` or `{`) now escapes string values and validates typed ones,
  as the HTTP transport does. A bare-string payload (Hisense's `KEY_POWER`,
  a whole-body `{volume}`) still goes out verbatim.

- **Tokio 1.53.1 -> 1.54.1.** Picks up the fix for the `AsyncFd` I/O-safety
  advisory RUSTSEC-2026-0386. `cargo audit` is clean of known vulnerabilities;
  only the already-known unmaintained `unsafe-libyaml` warning remains.

- **A smart lock is never in a group's "Turn all off".** The spec schema has
  no lock platform, so SESAME's and Yale's bolts are switches whose Off is
  `unlock`. The device screen asks before any switch on a lock moves; a group
  run cannot ask, and sent it. Lock devices, and any switch keyed or classed
  `lock` on any device, now bind no group command; their batteries still read.
- **An Android secure-storage reset is no longer read back as a secret.**
  When a read fails, flutter_secure_storage's `resetOnError` wipes every
  stored secret and answers with the text "Data has been reset", which was
  then used as a TLS pin (refusing every later handshake) or sent to a device
  as a credential. It now reads as nothing stored.
- **Home Assistant token no longer leaks into logs.** A corrupt stored config
  was logged via `'$e'`, and `FormatException.toString()` quotes a window of
  its source — which here was the *decrypted* config, exposing 36 contiguous
  characters of the long-lived access token and the entire webhook id to
  logcat and terminals. Now only the exception type is logged; `redact()` /
  `redactAll()` / `logSafeUrl()` helpers and a redacting `HaConfig.toString()`
  make a repeat structurally hard.
- `run-remote-mac.sh` no longer interpolates `--remote-dir` unescaped into
  remote `ssh` commands (a quote in the path could execute arbitrary commands
  on the remote Mac).

### Changed

- **Devices get an icon for what they are, not just their category.** Only
  31 of 231 specs declare a `pictogram`, so a laser distance meter drew the
  same sensor glyph as a thermometer, and an LED strip controller the same
  bulb as a bulb. `DevicePictogram.infer` now reads a token off a spec's name
  within its category (distance meter, thermometer, meat probe, soil, tank
  and radon sensors; LED strip, string lights, flow props, light panel, grow
  light; LED sign, name badge, glasses, mask, helmet, backpack; scooter,
  motorcycle, e-unicycle, OBD adapter; blood pressure, oximeter, glucose;
  fingerprint lock, DVR, sprinkler controller, thermal camera, massage gun,
  sunrise lamp; and about thirty more), each drawn by a bundled Material
  glyph that differs from its category's. 135 of the catalogue's specs get
  one. A spec's own `pictogram` still wins, and an
  inferred one is drawn only when every tied match agrees on it.

- **Vendor names read as names, and a radio's maker is not called the
  device's.** The IEEE and Bluetooth SIG registries hold names as filed
  ("Hon Hai Precision Ind. Co.,Ltd.", "SHENZHEN BILIAN ELECTRONIC CO.，LTD"),
  and the scan row, saved list, Wi-Fi tile and device header printed them raw.
  They now drop the legal form and parenthesised asides and stop shouting
  (`displayVendorName`). The chip and module houses that hold the address
  blocks of countless brands (Espressif, Texas Instruments, Nordic, Realtek,
  Foxconn, AzureWave, Tuya and others) get one short name each and are said
  as the radio's: "Espressif radio", a nameless device titled "Device with an
  Espressif radio", and "Radio made by" in place of "Address block" on the
  device header. A product vendor's block or company ID now wins over a
  radio vendor's when both are present.

- **The device screen retries a failed BLE connect by itself.** Only a
  connect the device never answered was retried; any other failure (Android's
  GATT 133, a BlueZ connection abort, a discovery the stack gave up on) went
  straight to "Could not connect" and a manual Retry that usually worked. The
  whole connect + discover now starts over up to twice more, after 1 s and
  then 2 s, inside the existing one-minute budget, with "Trying again..." on
  screen. Failures that are answers (Bluetooth off or absent, permission
  withheld, pairing required, an identifier the system forgot) still show at
  once.

- **The first-launch gate and the About screen ask for caution with
  everything in the app, and say not to rely on it for anything
  safety-critical.** A reading or a control can be wrong, late or
  missing: sync a glucose meter's history to see which breakfast spikes you,
  never to decide an insulin dose, and the same for blood pressure, oxygen,
  gas alarms, doors and anything that moves. `AppConstants.termsVersion` is
  now 2, so an install that accepted the old text sees the gate once more.
  The README and the App Store description draft carry the same sentence.

- **The spec catalogue stays in Rust, and a device spec crosses the FFI
  boundary once instead of on every call.** Three findings (F-024, F-025,
  F-059) were one shape: everything about a spec was asked by re-sending the
  spec. Parsing the catalogue shipped 200-odd fully expanded `DeviceSpecDto`s
  back to be decoded on the UI isolate; matching a connected device shipped all
  of them out again, once per connect and once per spec-choice change; and
  every BLE notification re-encoded the matched spec's YAML — up to 123 KB —
  once per subscribed widget, to decode a few bytes. All of it on the isolate
  that draws frames, and all of it timed, on a cold app, to land during the
  radar sweep.

  Now `rust/src/api/spec_handle.rs` holds the parses. `CatalogueHandle` is the
  catalogue, built 40 specs per event-loop turn and matched by index — two
  strings out, matched positions back — and `LoadedSpec` is one spec, addressed
  by a pointer. The Dart codec keeps the by-YAML signatures every caller
  already uses and simply sends the handle when it is holding the parse for
  that exact string, so a cold call costs what it always did and warms itself
  for the next one. A notification packet fanned out to seven sensor tiles is
  now decoded once, not seven times. On an Apple Silicon host: the catalogue
  load's synchronous share of the isolate fell from ~410 ms to ~3 ms, a match
  against the whole catalogue from ~78-91 ms to ~0.3-0.5 ms per call, and the
  marshalling for one decode against the largest bundled spec from ~10 ms to
  ~0.3 ms. The terms gate also starts the catalogue and number-registry loads,
  so neither begins when the first scan result arrives.

  Nothing was reimplemented to get there: each handle method and its by-YAML
  twin run the same function, `test/services/spec_catalogue_golden_test.dart`
  holds the two paths to identical answers over the entire vendored catalogue,
  and `test/services/spec_codec_ffi_budget_test.dart` keeps the numbers
  honest.

- **Wi-Fi adoption logs the whole conversation, under a new `[adopt]`
  category.** A failed Wemo setup used to leave three lines behind, two of them
  the same bare `TimeoutException after 0:00:10.000000` — which never said
  which exchange timed out, on which port, or how far the flow had got. Now
  every step is on the record: the probe plan and its worst case (nine ports at
  ten seconds each is a minute and a half of silence), which port answered and
  what its `setup.xml` published (including the `rtos`/`iot` markers that pick
  the credential layout), the AP list with the unjoinable entries called out,
  each credential variant as it is tried, and — the fact the device itself
  never reports — **which variant the hardware finally accepted**. Every SOAP
  deadline now names its own action and URL instead of throwing an anonymous
  `TimeoutException`. The passphrase and the device serial stay out of it: the
  transcript carries their lengths and the MAC's manufacturer half, which is
  what diagnoses a swapped `MetaInfo` field without printing a device's
  identity into a screen share.
- **`./scripts/update-specs.sh` builds the spec index when the source cannot
  have a current one.** Upstream generates `device-specs/index.json` in CI and
  commits it after a spec merges, so a spec *branch* — or a local checkout with
  an uncommitted spec, which is how a spec and the app get written together —
  carries an index that predates the spec being tested. The app's loader is
  index-driven, so the device it names simply would not appear. The refresh now
  runs upstream's own generator over the specs it just vendored whenever the
  source is a local checkout, and on demand for any source with
  `--rebuild-index` (`--no-rebuild-index` opts out). The rebuild is left
  uncommitted deliberately: committing it would make the next `git subtree
  pull` merge our generated index against upstream's, which is the conflict
  upstream moved the build into CI to end — so a later pull discards it before
  pulling, and rebuilds after. `--check` gained the matching pair: it tolerates
  that one file being dirty when it verifies byte-for-byte as generator output
  over the vendored specs, and it now fails when the index and the specs beside
  it name different sets, which is the same invariant
  `rust/tests/vendored_assets.rs` enforces but reported at refresh time with
  the command that fixes it. The rebuild and the verification want a python3
  with `pyyaml` + `jsonschema` (`PYTHON=` overrides the interpreter); nothing
  else in this repo does, and a clean vendored tree never asks for them
- **An Airthings dashboard now shows every sensor the unit has, wherever the
  firmware puts it.** Refreshed vendored protocol-specs: temperature and
  humidity gain bindings on each Wave model's combined packet — the source
  the vendor app itself reads, and the only one verified against live
  traffic — ordered ahead of the SIG environmental-sensing characteristics,
  which are app-derived and unobserved in capture. A Wave whose firmware
  never exposes 2A6E/2A6F used to show radon and battery and nothing else;
  its temperature and humidity tiles now come from the same packet its radon
  already did. Also newly on the grid: Ambient Light on Wave Gen 2, Plus and
  Mini (raw 0–255 counts — deliberately no illuminance class, since counts
  are not lux; `mdi:brightness-5` joins the icon table for it) and Gen 1's
  dedicated 1-hour radon average beside the 24 h and long-term ones. No app
  code beyond the icon glyph: the tiles exist because the spec now declares
  the entities.

- **The BLE scan runs by itself, and keeps running.** Discovery was a button
  press with a 30-second window: whatever was advertising during those seconds
  was the answer, and a device powered on a minute later never appeared unless
  someone pressed Scan again. The Nearby tab now scans from the moment it opens
  until it is told to stop — `BleService.scan(timeout: null)` keeps the stream
  open — so a device that wakes up, is walked into the room, or is plugged in
  while the app is watching simply turns up.

  The scan asks the platform for `continuousUpdates`, which is what makes the
  rest of this possible: without it Android suppresses same-payload
  advertisements and Apple platforms coalesce duplicates, so a device is
  reported once and there is no way to tell "still here" from "switched off an
  hour ago". The coalescer only passes on a change or a five-second heartbeat,
  and the list repaints at most every 400ms — except for a newly-found device,
  which repaints at once.

  How hard the radio listens depends on whose idea the scan was
  (`ScanIntensity`). Everything the screen starts by itself — launch, a tab
  or lifecycle resume, the radio coming back — runs *ambient*: Android's
  balanced scan mode, which duty-cycles the radio to roughly a quarter and is
  the single biggest energy saving the scan has. Pressing Scan (or a Retry)
  buys an *active* burst: thirty seconds of continuous low-latency listening
  — someone hunting for a device right now should not wait on a duty cycle —
  after which the scan seamlessly downshifts to ambient, because a mode that
  one tap re-pins for the whole session would hinge the energy story on
  nobody pressing the tab's most prominent button. The advertisement divisor
  (2, to halve platform-channel traffic) now applies only to active scans:
  balanced has already thinned receptions at the radio, and stacking the two
  would double a sleepy sensor's reception gaps. Apple platforms expose no
  scan-mode knob, so there the intensity changes nothing and the cost stays
  bounded by the tab/lifecycle gating.

  A scan that never ends has to be careful about when it runs, so it does not:
  it pauses while the app is in the background (where the OS would not deliver
  results anyway) and while another tab is selected — `HomeShell` keeps all
  three alive in an IndexedStack, which is right for their state and wrong for
  their radios — and resumes on return with the list it built still there,
  aged accordingly. Resuming includes coming back out of the "Bluetooth is
  turned off" state someone has just left the app to fix. It also restarts the
  platform scan every 15 minutes, because Android silently converts a
  30-minute-old scan into an opportunistic one, and it notices the radio being
  switched off underneath it rather than sitting there claiming to search.

  Two more habits the session-long shape demands. Bluetooth switched back on
  resumes the scan by itself: on Android the radio is toggled from quick
  settings without the app ever losing focus, so no lifecycle event announces
  the fix, and the screen otherwise kept showing "Bluetooth is turned off" —
  with a Retry button — for a problem the user had already solved. A new
  `BleService.adapterReady()` stream carries the signal, and the resume runs
  through the same guard as every other automatic restart, so it never
  overrides a user's stop. And the off-tab stop waits two seconds before
  touching the radio: every return to the tab is a native scan start, Android
  blocks an app that starts more than five scans in thirty seconds, and a
  glance at the Saved tab should not spend one of them.

  The FAB now says what there is to do rather than what is happening. While a
  scan runs it is a small round stop button — the radar already reads as
  "scanning", and a full-width bar over the results would be shouting an offer
  nobody came for — with "saves battery" in its tooltip, since that is the
  reason to press it. Stopped, it is the wide "Scan" button again, because
  then nothing is happening and the way back has to be obvious. A scan stopped
  from it stays stopped: not through a tab switch, a backgrounding, or a trip
  into a device screen.

- **The scan list holds still enough to tap.** Rows were ordered on the raw
  dBm, which a continuous scan updates several times a second — and a reading
  wanders a few dB while nothing physically moves, so neighbouring rows traded
  places continuously and the row under a finger could change between deciding
  to tap and tapping. Ordering is now by the same four-step band the signal
  meter draws — one `signalBars` behind the meter, the ordering, and the
  "Strong/Good/Fair/Weak signal" caption, which previously carried its own
  thresholds and could say "Good" over two bars — then by which device was
  found first. Both keys are things that do not move, so a row changes
  position only when the device genuinely does.

- **Every dead-end on the device screen offers "Try to find device".** The
  hot/cold locator was only reachable from the connected header — but a
  FAILED or LOST connection is when "where is this thing?" is the actual
  question, since it usually means out of range or powered off. The
  connection-failed and disconnected states now carry a quieter second
  button under their Retry/Reconnect: it re-attempts the connect (the
  locator pings the live link's RSSI, so finding is connect-first — hence
  "try") and lands straight in the find screen when the link comes up. A
  failed attempt returns to the error state, which is itself an answer to
  "is it near me", and a later plain Retry does not surprise-open the
  locator.

- **Devices that have gone quiet are flagged instead of quietly disappearing.**
  A row used to be dropped after sitting out two scan windows, which meant a
  device that had been unplugged looked exactly like one that had never been
  found — the row was simply gone. Every device now carries `lastSeen` (the
  advertisement's own timestamp, so a silent device is not refreshed by a
  neighbour's traffic), and silence is read in two stages: past 90 seconds the
  row gets a warning glyph, says how long it has been quiet, drops its signal
  meter — that reading is a memory, not a measurement — and sinks below the
  devices still being heard; past five minutes it is dropped, since by then a
  tap on it can only end in a connect timeout. Ninety seconds rather than the
  forty this branch first shipped, because the ambient scan's duty cycle
  lengthens honest reception gaps: a sleepy sensor advertising every 10s is
  caught on average once per ~40s under a quarter duty cycle, and a threshold
  sized for continuous listening would flicker warnings over devices that are
  quietly fine.

- **Image upload is a generic pipeline now, not a SmartDawn one.** Seven
  devices in the catalogue declare an `image_upload` feature across six
  handlers and five pixel formats, and the app drove one — with the pipeline
  and the algorithms in a single file, so the sixth device would have meant a
  sixth copy of the pipeline. `protocol/image_upload.rs` is the shared part:
  resolve the command and bulk channels, open the session, encode the canvas,
  fragment, write. Everything it needs is data a spec already states.
  `daniao.rs` keeps what genuinely cannot be YAML — the palette+RLE pixel
  codec and the `daniao_fragment` header — and drops from 487 non-test lines
  to 286, all of it algorithm.

  The line is deliberate: a spec *names* an algorithm and the pipeline runs
  it, exactly as `protocol_handler` and `framing.scheme` already work.
  Expressing a pixel codec in YAML would mean inventing a bytecode —
  untypeable, untestable, and it would make a downloadable spec pack
  executable. So adding a display is: write the spec, and add a codec only if
  its pixel encoding is genuinely new. Proved rather than asserted — a test
  runs the pipeline on a made-up device with a different framing scheme, a
  different codec, different UUIDs and a different opener, none of which
  SmartDawn shares.

  One behaviour change fell out: the canvas ceiling is the spec's
  `max_width`/`max_height` now, where the old code hardcoded 256. SmartDawn
  declares 255 (it reports resolution in u8 advertisement fields), so a
  256-wide canvas is correctly refused where it used to be accepted. The
  codec's own u8 chunk coordinates still cap at 256, and the tighter of the
  two binds.
- **A command whose bytes this app cannot produce no longer offers a Send.**
  Two specs this branch made parseable exposed the same gap from opposite
  sides, and both were newly reachable precisely because the specs now load.
  `CommandDto.is_encodable` consulted only the command, so a characteristic
  declaring a `framing` or `encryption` transform this crate does not execute
  still had every command on it listed as sendable — seeblue's templates are
  the packet, with the SEEBlue envelope belonging to the characteristic, so a
  raw write reached the device as a packet it will not answer. And a template
  referencing a `bytes` parameter was reported encodable although the FFI
  carries parameters as `f64` and the encoder has no representation for raw
  octets, so Fardriver's `write_parameter` enabled a Send that failed on every
  press. Both now report themselves unsupported, naming the framing scheme or
  the parameter, and the same gate runs in the encoder — the single source of
  truth the codebase already claimed but only applied to the entity path.
- **The SmartDawn upload flow is driven by the spec, not by constants beside
  it.** The handler already resolved its two channels from the spec's `framing`
  blocks and built its session-open packets from the spec's command templates,
  so message types and field encodings were the spec's to change. Three things
  were not: which commands open a session and in what order, which buffer tag
  the flow writes under on the bulk channel, and where the vendor encoder
  flushes a chunk. Those describe SmartDawn's upload rather than the fragment
  scheme, so a sibling device on the same platform with a different opener
  needed a code change. They now come from the feature's `session_open` and
  `channel_tag` and the bulk channel's `framing.max_chunk_size`, with the old
  constants kept as the fallback for a spec pack written before those keys
  existed. Four tests change one declaration each and assert the bytes move
  with it — without those, every value the handler reads is also the value it
  used to hardcode, so a test against the shipped spec would pass either way.
- **Two vendored specs that failed to parse now load**, upstream: 36 commands
  and a 500-line register map that reached nobody. `seeblue-motorcycle-led`
  spelled its transport envelope into nine command templates as placeholders
  no command declared, and `fardriver-controller` bounded a `bytes` parameter
  with `min`/`max`, which mean a numeric range a run of octets does not have.
  The `KNOWN_BAD` allowlist in `rust/tests/vendored_assets.rs` is empty as a
  result — kept, because upstream now enforces both rules, so a spec should
  not arrive broken that way again.
- **Four spec keys the app was ignoring now drive it, and one it was carrying
  is gone.** Each had real information in the catalogue reaching nothing.
  - **`endianness` on `format:` fields.** The decoder hardcoded little-endian.
    Six fields across `xiaomi-miflora` and `pax-vape` declared byte order, all
    saying `little`, into a key the BLE schema did not define — so nothing
    decoded wrong and nothing would have said so if it had. The schema
    declares it now (same enum and default as the bus fields it mirrors) and
    the decoder consults it. A byte-swapped reading is not visibly broken, it
    is a different plausible number: a big-endian `0x0100` reads as 1 rather
    than 256.
  - **`entity.icon`.** The cards derived every icon from `device_class`, which
    has nothing to say about `gerbing-thermogauge`'s heat levels — `number`
    entities with no class that means "this warms you up". The spec's `icon`
    now wins, translated from its MDI name into the Material glyph this app
    can draw (`lib/core/entity_icon.dart`); `device_class` remains the answer
    for the entities that do not state one, so nothing regresses and an
    unmapped name degrades to exactly the old behaviour.
  - **`entity.precision`.** Display rounding, which is a different question
    from the transform's implied decimal places: the transform says how finely
    the value was *encoded*, `precision` how finely the device actually knows
    it. Presentation only — controls still seed from the unrounded number, so
    a slider cannot write its own rounding back to the device.
  - **`locate` on a command** (new upstream). The Find view classified alert
    commands by matching their names against six token sets, four of which
    existed only to take matches back: across the 350 BLE commands in the
    catalogue, `play_effect`, `set_mode`, `identify` and `set_volume_low` all
    read as locators and none is one, while `flash_firmware` reads as one and
    must never be one tap away. A command can now say what it is, and two do.
    The name heuristic stays as the fallback for spec packs that have not
    caught up, and the danger-token veto applies to declared locators too — a
    third-party pack is not obliged to have run the schema.
  - **`parameters.color_order` is gone.** It declared RGB channel order beside
    a `template` that already emitted the channels in an order, with nothing
    saying which won if they disagreed. It never crossed the FFI, all eight
    uses said `rgb`, and every one sat next to a template already naming
    `{red}`/`{green}`/`{blue}` in that order. The parser still absorbs the key
    so a spec pack written against the older schema loads rather than failing
    whole.
- **`assets/` is gone; everything ships from the vendored subtree.** Both the
  device specs and the number registries were duplicated — 1.2MB and 1.7MB of
  byte-identical copies of `vendor/protocol-specs/`, made by
  `scripts/sync_device_specs.sh` and committed alongside their originals. Two
  copies of the same data with nothing checking they agree is a bug waiting for
  someone to edit the wrong one.

  `pubspec.yaml` now bundles the subtree paths directly, and the loader reads
  upstream's own `index.json` instead of a rewritten `manifest.json`. Refreshing
  the catalogue becomes `git subtree pull` and nothing else, so
  `sync_device_specs.sh` is deleted rather than kept as a step people can forget.

  Not symlinks: a Windows checkout without developer mode or `core.symlinks`
  writes a text file containing a path, and Flutter's asset pipeline treats
  symlinks inconsistently across platforms. Both failures are silent — an empty
  catalogue, no error — where a wrong path is a loud missing asset.

  **Remote spec packs are unaffected**, and now have tests saying so: bundled
  specs are keyed by subtree asset path and remote ones by `pack:<name>/<file>`,
  and the two namespaces are pinned as non-overlapping so neither half can
  shadow the other in the merged catalogue.
- **`scripts/update-specs.sh` gained a `--check` mode, and CI runs it.** The
  script wraps stock `git subtree pull --squash` — that has not changed, and
  doing the subtree commands by hand still works — but its checking half was
  only ever reachable by doing a pull, so nothing verified the vendored tree on
  an ordinary commit. `--check` is that half alone: no network, no pull, works
  on a shallow clone.

  It also checks something new. The subtree is vendored *unmodified*, and an
  edit made to `vendor/protocol-specs/` here instead of upstream reads as an
  ordinary spec change in review, then silently reverts at the next refresh.
  `--check` compares the vendored tree's hash against the squash commit's —
  a squash commit's tree *is* the subtree's content — so it catches every way
  the prefix can drift, including the two that no walk over commits can see: a
  conflict resolved by editing the spec (recorded in the merge commit itself)
  and a local edit that auto-merges cleanly during a pull (recorded before it).
  Uncommitted and untracked files under the prefix count too; Flutter bundles
  an unstaged YAML in `device-specs/devices/` exactly like a real one. This is
  why the `analyze` job now checks out full history.

  The bundled-path assertions are read out of `pubspec.yaml` rather than
  repeated in the script. The old hardcoded list covered whatever was true the
  day it was written: a registry added to `assets:` afterwards shipped in the
  app and was checked by nobody.

  The pull path picked up the three things that made its failures cryptic: a
  preflight for git-subtree not being installed (it is contrib, and Apple's git
  omits it) rather than `git: 'subtree' is not a git command`; a pre-fetch of
  the recorded upstream commit, which git 2.42+ does itself but older git dies
  on; and triage for upstream having rewritten history away from that commit,
  which now prints the `git subtree add` re-baseline instead of `fatal: could
  not rev-parse split hash`.
- **iOS deployment target 12.0 → 13.0.** Flutter 3.44 no longer supports an
  iOS 12 target. The Podfile now pins the platform explicitly rather than
  leaving it commented out, so CocoaPods and the Xcode project cannot drift
  apart. Flutter 3.44 also stopped building 32-bit x86 for Android, so the APK
  ABI assertions no longer name it.

### Fixed

- **Weekly review sweep (2026-11-10).** Found by reading the week's merges;
  none run on hardware.
  - *Device reports:* a nameless device reopened from Saved Devices no longer
    reports its Bluetooth address as its "advertised name"; "What's sent" and
    the privacy notes now say the advertised name is included; a report that
    reaches the server while its banner is being torn down is still marked
    sent; a Roomba's section-at-a-time state no longer files "unmapped state"
    findings.
  - *Wi-Fi:* a variant probe that misses one poll no longer drops the
    probe-scoped entities for the life of the screen (Elgato); Yeelight and
    LimitlessLED sends go to the spec's port, not another service's
    discovered one; pride mode no longer doubles a LimitlessLED zone's ON,
    reports a strip whose rainbow effect could not be found as failed, and a
    hue-only light no longer offers pastels it would send as full colour; the
    LocalThings link no longer borrows another service's port.
  - *Printing:* canvas sizes are overflow-checked and an over-long Brother
    label is refused before its head canvas is allocated; SDP nesting is
    bounded; HEIC photos print on paper; an `_ipps`-only advert is not sent
    plain IPP on its TLS port; a second tap on Print is not a second label;
    Android does not replay a share from Recents.
  - *Health and IPL:* QardioArm keeps its own cards instead of a panel that
    could not decode it; a monitor that needs pairing says so; an empty PO60
    sync ends instead of spinning; a 0/0 pressure is not "Normal"; a Braun
    command the device acknowledged is no longer reported as unacknowledged
    when its completion is late.
  - *Follow-ups:* Brother copies go as pages of one job instead of a
    connection each; report redaction also catches address tails
    (`shelly1-AABBCC`), serials and IPv6, redacts an unrecognised option the
    same way, drops unparseable mDNS sightings, and findings already handled
    no longer use up the per-device cap; an oximeter frame with zeros in it is
    "no reading", not 0 %; a PO60 sync skips a record it cannot read (and
    says how many), keeps a session carried by the end-of-transfer record, and
    its timeout restarts on progress; a name-matched spec is credited for the
    declared services a unit does carry, so one missing an optional service
    no longer loses to a looser spec that declares fewer.
  - *Read-only handlers:* a dropped BLE link is reported; a SunSpec socket
    drop does not hide the meter for the session; an AC Infinity stored-level
    reply does not clear the stale warning; BiSecur's 2 s position-poll floor
    holds across reads.

- **A Roomba screen closed during its TLS handshake no longer leaves a ghost
  session on the robot.** Closing the session while the socket was still
  connecting found nothing to shut, and the connect that finished afterwards
  logged in, held the robot's one local client slot and kept pinging it until
  the robot evicted it. A connect now checks, after each wait, that nothing
  closed it meanwhile.
- **Android radio cables report permission and connection failures correctly.**
  Refusing the USB permission prompt now says to allow it, where it read "The
  radio did not finish" (the plugin reports a refusal as an error, not the
  empty answer the app expected); a cable yanked mid-session fails the next
  read at once instead of after its timeout.
- **Home Assistant on an IPv6-only LAN.** A unique-local (`fd00::/8`),
  link-local or loopback IPv6 address is classed as the home network, not as a
  public address to be warned about and told to check its port forwarding.
- **A spec pack every spec of which was refused says why.** It read as a
  download failure ("check your connection"); the install result now carries
  each spec's reason — not a valid spec, or weakens the built-in it replaces.
- **Linux: a device the direct-ATT path took over mid-discovery reports its
  real MTU.** It was flagged "unknown" while BlueZ still held the link and kept
  reading as 512 after the hand-over.

- **A BF-F8HP is no longer programmed as a UV-5R, or a UV-5R as a BF-F8HP.**
  The cable driver's firmware check guarded only the UV-82HP. The F8HP's
  first ident is the UV-5R's, so each radio answers the other's profile, and
  a mismatch went through: an F8HP reporting `BFT`, `N5R3` or `BFP3V3 F`,
  programmed as the two-level UV-5R, had a new Low channel written as its
  Med (4 W), and a UV-5R reporting `BFB297`, programmed as the F8HP, as an
  index its two-level table never defined. The check now refuses a profile
  whenever the firmware names only CHIRP models with another power table,
  and the refusal names the model to choose. Firmware CHIRP lists for models
  of both tables (`N5RV`, `HN5RV01`, `N5R2`) still allows either.

- **A Wi-Fi slider sends a whole number when its step is whole.** Flutter's
  Slider reports a stop as `k / n * (max - min) + min`, which floating point
  does not always land exactly: stop 23 of OpenEVSE's 6–48 A charge limit is
  29.000000000000004, and several stops of a SoundTouch's 0–100 volume are a
  hair off a whole number too. The number card sent those as "29.0", Rust
  refused it for an integer parameter, and the slider rolled back. The number,
  fan and cover sliders now snap to the entity's declared step and send the
  value printed to that step's precision. A cover with no step drops a whole
  number's ".0" too, so a position of 50 goes out as "50".

- **Wi-Fi lights show whether they are on, how bright they are, and their
  white point.** A light's spec names roles (`is_on`, `brightness`,
  `color_temperature`) and no single `value`. The network read looked only at
  `value`, so a Kasa bulb or light strip, an Elgato light, a Divoom Pixoo and
  a ratgdo garage light all opened on "Ready" with the brightness slider at
  the top, whatever the light was doing. A new role read (`read_network_entity_roles`) feeds the
  light card. The power rule (`on_when` / `on_value`, including a text
  `on_value` such as "ON") decides only `is_on`. A path into an array, such as
  an Elgato's `lights[0].on`, is read from the JSON the reply carried. On a
  hub, an instanced light no longer reads a brightness of 77 as "on" because
  the mapping declared `on_when: nonzero`.

- **An Elgato light keeps its controls after the first poll.** The Elgato
  family tells a Key Light from a Light Strip by what its reply's
  `lights[0]` carries (`temperature`, `hue`, `scene`). Those checks step into
  an array, and the app only looked for them as plain keys of the reply, so
  none of them ever matched. The light's card was on screen until
  `/elgato/lights` answered and then disappeared, leaving only Identify. A
  variant check can now look inside an array the reply carried, the same way
  the light's own readings already do.

- **A garage door shows whether it is open, and where.** A ratgdo door
  reports `state` (OPEN or CLOSED) and `position` (0 to 1), not one value.
  The cover card looked only for a single value, so it showed no state and,
  without a live position, never drew its position slider. The card now
  reads both. After a send, the door's next reading also replaces a position
  you dragged to, as it already did for covers that report a single value.

- **Switches that report power by name show whether they are on.** A Denon
  receiver's Power and Mute, and ratgdo's remote lock-out, report their
  on/off as `is_on` rather than a single value. The switch card read "State
  unknown" and drew its toggle Off, whether the receiver was on or in
  standby. It now reads `is_on`.

- **A group "turn off" reaches a Wi-Fi light that is on.** A group turn-off
  sends a toggle only after reading that the device is on. That read
  looked only for a single value, which no Wi-Fi light reports, so every
  such light came back "Power state unknown" and was left on. The group
  runner now reads the light's `is_on`, as the device screen does.

- **A command split across packets reaches the device in one piece.** An
  Orba's BLE-MIDI SysEx goes out as several GATT writes that the device
  reassembles in arrival order. Each packet was its own write, and
  flutter_blue_plus queues writes one call at a time, so a second command
  tapped mid-send put its packets between the first's (`a1 b1 a2 b2 a3 f7 f7`
  on the wire). Both messages were corrupt, and the screen said "Sent" for
  both. RealBleService now queues every write to a device in order and sends
  a packetized command as a single unit, so no other write can land in the
  middle of it. A command cut off partway still reports how many of its
  packets were sent.

- **A float32 setpoint is sent with its fraction.** A `number` entity whose
  `set_value` command takes a float32 parameter, or that writes straight to a
  one-field float32 characteristic, had its value rounded to a whole number
  on the way out: 0.3 went out as 0.0, 0.5 as 1.0, and a 23.5 direct write as
  24.0, while the same command sent from the command browser kept 0.5. The
  setpoint write now inverts the spec's transform without rounding for a
  float target. A float32 direct write also no longer advertises ±2^53 as its
  setpoint range when the entity declares none (that number was the
  parser's cap on the schema's integer bounds, not a device limit), so the
  card offers its stepper instead of a slider across nine quadrillion.

- **Home Assistant receives a float32 reading as the number it decodes to.**
  The forwarder re-derived a reading's decimals from its scale and offset, and
  a bare float32 has neither, so it rounded: the Hot Wheels portal's 0.144641
  m/s speed reached Home Assistant's long-term statistics as 0. It now sends
  the reading at the places the decoder rendered it at.

- **The UV-5G Mini's GMRS channels 1–30 are left as the radio has them.**
  CHIRP treats the first 30 memories of a UV-5G Mini as its fixed GMRS plan
  (frequency, duplex and offset immutable; 8–14 held to narrow and low
  power), but the app wrote a plan over them from channel 1, and read them
  into a plan that then wrote them again after it. A write now leaves
  records 1–30 byte for byte as read and places the plan from channel 31; a
  read leaves them out of the plan; the plan holds 969 channels and the
  screens number and describe it that way. Not yet confirmed on a radio.

- **A UV-5G Mini plan exported for CHIRP is numbered from 31.** The CSV
  export numbered every plan's `Location` from 1, but CHIRP holds a UV-5G
  Mini's 1–30 as its fixed GMRS channels and will not change their
  frequencies, so an exported plan imported into CHIRP landed on them, and
  disagreed with where the app itself writes the plan. A plan's export is
  now numbered as its radio numbers it; every other radio, and a plan for a
  radio this build does not know, still counts from 1.

- **A slow stored save waits for the device to commit before playing it.**
  Saving a picture or text to an LED panel started its 10 s "did it commit?"
  wait at the first upload packet instead of the last. A container that takes
  longer than that to write (a 255x255 picture is ~260 writes at iOS's MTU)
  ran the wait out mid-upload, so the app played a design the device had not
  committed yet (which the device ignores), reported "did not confirm — try
  Replay", and never read the confirmation that arrived a moment later. The
  wait now starts once the last packet is out, as animation saves already
  did.

- **A new stored design no longer lands on another design's device slot.** A
  fresh picture, text or animation id was taken from the clock and checked
  against nothing. An animation is stored as one still per frame, each under
  its own id, but its replay-list entry names only the first. So a later
  picture could get the id of one of its frames: it overwrote that frame on
  the device, and the list held two entries pointing at one slot. New ids now
  skip every id the saved designs use, frame ids included, and an animation
  gets a run of ids that are all free.

- **A refused BLE setpoint puts the slider back.** On a BLE `number`/`climate`
  card, a value the device or the codec refused left the slider at that
  value, with only the error line saying otherwise, until the user dragged
  again. The slider now goes back to the device's reading, or to the last
  value a write-only setpoint accepted. A write the device never answered
  (timed out, or the link dropped first) keeps its value, because the device
  may have taken it. So does a failed action that carried no value. This is
  the same rule the network screen's sliders follow.

- **A light's colour temperature reads "not set" until something sets it.**
  With no reading, the card made up 3500 K and clamped it into the light's
  range. An Elgato (143–344 mired) opened at "344 mired", and the screen
  reader announced that as the light's setting. Until a reading or a drag
  gives a value, the card now shows "—" and the screen reader says "Colour
  temperature not set".

- **A background poll no longer briefly undoes a change you just made.** A
  state poll that was already in flight when a command went out could land
  after the command's own read-back. It then put the old state back on
  screen, and dropped a slider you were holding, for up to four seconds. The
  poll now ignores its reply if a send began while it was waiting, the same
  guard the keyboard-focus poll already had.

- **A SOAP command refuses an argument its spec says cannot exist.** The
  SOAP renderer was the one network transport that checked no declared type
  or bounds. A Wemo Crock-Pot cook time of `-5<x/>` went out as
  `<time>-5&lt;x/&gt;</time>`, which is well-formed XML and an impossible
  time, sent to a cooker that is running. A substituted argument whose
  parameter declares a non-string type must now be that type and inside its
  `min`/`max`, or the command fails naming the parameter, as on HTTP, MQTT
  and BLE. String arguments, such as a Wi-Fi SSID, are escaped as before.
  All 116 SOAP commands in the catalogue still render.

- **A pulled programming cable fails the session at once on Linux and
  macOS.** A serial read that returned end of file was counted as progress,
  so the read spun a CPU core at 100% until the step timed out, and then
  passed for a slow radio. It is now an error straight away; in the middle
  of a write the screen still says the radio may hold part of the write and
  names the backup to restore.

- **A frequency finer than 10 Hz is refused on every radio.** The UV-17Pro
  family's encoder truncated it (146.520005 MHz went to a Mini as 146.52000)
  while the UV-5R family's refused the same channel; both now refuse it.

- **The channel editor refuses a frequency finer than 10 Hz.** Every radio
  here stores a frequency in tens of hertz, and the codecs refuse a finer
  one — but only at write time, after the radio had been read and backed
  up. A frequency such as 146.520005 MHz is now refused as it is typed,
  with a message saying the radio holds five decimal places of MHz at most,
  and a plan saved before this is refused on the radio screen before
  anything is read.

- **A RepeaterBook tone the radios cannot hold is read as no tone.** A DCS
  code off the standard table (`D777`) made the whole write fail after the
  read and backup with only "The radio did not finish.", and a value such as
  `1750` was written as a 1750.0 Hz CTCSS tone. Only tones on the app's
  CTCSS and DCS tables are taken now, as for a radio's own channels.

- **A stored plan's tone off the standard tables loads as no tone.** A plan
  saved or imported with a DCS code off the table (or a CTCSS value under
  60 Hz) loaded as it was and then failed the write after the read and
  backup; any other off-table CTCSS value was written as a tone the editor
  never offers. Loading now keeps only the tones the radio's own read and
  the RepeaterBook reader keep, as no tone otherwise; the channel and the
  rest of the plan load as before.

- **A number typed with a decimal comma is accepted.**
  An iOS decimal pad in German, French, Spanish, Italian, Portuguese or
  Dutch has a comma key and no period, so "146,940" was refused as not
  looking like 146.940, and a latitude could not be typed at all. The
  channel editor, the hand-entered position, the network device number
  dialog, a typed command's raw float field and the Rabbit Air Set dialog
  now read one decimal comma as the point. The Rabbit Air dialog also
  refuses a value that is not finite: "NaN" passed its bounds check and went
  out to the purifier as a `set_value`.

- **A long channel name is shortened between whole characters.** Names were
  cut by UTF-16 code units, so an emoji at the limit was split in half and
  reached the radio as a space; a name with one emoji was also cut a letter
  early. The limit is now counted the way the radio stores names, and a
  character is kept or dropped whole.

- **With two packs carrying the same device, the newer one wins.** Packs
  were fed to the catalogue newest first, and the catalogue keeps the last
  copy of a device, so the older pack's spec was the one in force — and
  refreshing a pack to pick up its fix made it lose. Packs now load oldest
  first: the most recently installed or refreshed pack's copy wins, as a pack
  already wins over the built-in spec it replaces.

- **Two packs can no longer hide each other's specs.** A pack spec was keyed
  by the pack's name and the manifest path, so a pack "a" listing
  `b/c.yaml` and a pack "a/b" listing `c.yaml` shared one key: both
  installed, and one spec silently vanished from the catalogue, while the
  install screen credited "a" with the built-ins "a/b" replaces. Keys now
  name the pack's directory and the spec's file in it, which are unique;
  stored spec choices are unaffected.

- **A removed spec pack stays removed.** When a reinstall could not delete
  the previous version it had set aside, removing the pack later left that
  copy behind, and the next launch restored it — the pack came back at its
  old version. Removing a pack now deletes its set-aside and staging copies
  too.

- **Repeater listings are no longer kept in Documents.** The RepeaterBook and
  myGMRS listings cache, several megabytes per state and re-downloadable,
  lived in the app's Documents directory, which iOS backs up to iCloud. It
  now lives in Application Support, like the spec packs. On iOS, Android and
  macOS, where Documents is the app's own, an existing copy is moved there on
  first use (or deleted when one is already there), so existing installs do
  not keep the orphaned megabytes. On Linux and Windows desktop, Documents is
  the user's shared folder, so the old copy is left alone. Codeplug backups
  stay in Documents.

- **A float32 reading keeps its decimals under an integral scale.** A float32
  field rendered with six places only when it declared neither `scale` nor
  `value_offset`; any whole-number transform rendered it with none, so a
  `scale: 64` speed of 9.257 read "9" and `scale: 1.0` turned 0.1446 into "0".
  The same happened in the app when an entity's own `state_mapping.scale`
  applied. A float now keeps every place worth showing whatever its
  transform, still narrowed by an entity's declared `precision`.

- **Orba-framed commands no longer appear as switches, sliders or find
  buttons that can only fail.** The Orba's BLE-MIDI framing is sent as
  several ordered writes, but the entity cards, group operations, setpoint
  writes and the find-device button each send one, and the one-write encoder
  refuses the scheme. A spec binding a switch or number entity, or declaring
  a `locate` command, on such a characteristic therefore drew a control whose
  every press failed. Those controls are no longer offered there; the
  commands stay in the command browser, which sends every write they take.

- **Mock mode shows a float32 field's fractional `mock_default`.** The
  simulator read every `mock_default` as an integer, so `mock_default: 0.5` on
  a float32 field was refused and the field demoed as 0. A float32 now takes
  its default as a float, in the field's byte order; one no float32 can hold
  falls back to the usual heuristic.

- **The spec parser refuses a NaN default and an integer `auto` role on a
  float32.** `default: .nan` passed the range check (every comparison with
  NaN is false), so the command loaded, resolved into controls, and failed
  every send. And `type: float32` with `auto: packet_length` or a checksum
  role loaded clean, then wrote the integer's bytes into the four-byte float
  slot, or sent the checksum as a float. Both are now load errors that name
  the parameter; `auto: sequence` on a float32 still loads. No bundled spec
  declares either.

- **A double tap on a typed command sends it once.** The Send button only
  disabled itself on the next frame, so two taps in one frame both encoded
  and wrote the command. An advanced command's confirmation dialog left the
  same opening for as long as it was up. A command now ignores a second send
  while its first is still running.

- **A blank value hidden with the spec's defaults no longer blocks Send.**
  Showing the "values the spec fills in", clearing one of the raw number
  fields (Mousr's `move` has three) and hiding them again made Send answer
  "Enter a finite number for Speed" with no Speed field on screen, although
  the encoder would fill that value in itself. Only a field whose value would
  be sent can block the send now.

- **A partly sent command no longer shows internal error text.** "Only 1 of 3
  packets were sent" went on to print the raw cause, e.g. "Cause: Bad state:
  …" or "PlatformException(…)". The cause now goes through the same filter as
  every other error message: a reason written for the user, such as the
  device disconnecting, is still shown, and anything else goes to the log.

- **A failed save no longer leaves the LED editor listening for a reply.**
  When the effect-list request that follows a stored upload failed (a dropped
  link, a refused write), the editor kept its subscription to the device's
  reply channel until it was closed. It now lets go as soon as the request
  fails.

- **A text save the phone cannot draw says so.** If the graphics engine failed
  to hand back the rendered text, the save stopped on a bare null-check error
  and showed "Could not save to the device.", blaming a device that had been
  sent nothing. It now reports that the text could not be drawn and nothing
  was sent.

- **Darwin BLE no longer crashes on null options or descriptor values.** The
  last BSD-licensed `flutter_blue_plus_darwin` now comes from a local override
  with two guards: `setOptions` ignores `NSNull` instead of sending it
  `boolValue`, and a nil or unsupported descriptor value is returned as an
  empty value rather than inserted into an `NSDictionary` literal. Not as
  `NSNull`: the Dart side reads `value` as a non-nullable `Uint8List`, so a
  null threw in the handler and a failed descriptor read waited out its 15 s
  timeout instead of reporting its error. The rest of the plugin stays at
  7.0.3; no commercial 2.x dependency or telemetry is involved.

- **Sengled and BiSecur discovery use the catalogue's UDP path.** The coverage
  table now records Sengled's JSON probe as performed, and the generic reply
  reader understands XML attributes, so a BiSecur LogicBox can be identified by
  its MAC without confusing it with Govee's JSON replies on the same ports.
  `listen_port` now travels from the spec through the UDP DTO to the socket:
  a probe answered on another port binds that port before sending (BiSecur
  4001 -> 4002) rather than being dropped.

- **Generic colour-temperature controls keep the spec's unit.** A network light
  whose command takes mireds now shows and sends mireds instead of presenting
  the same number as Kelvin; percent-based controls can declare percent too.
  The resolved network action carries its primary parameter's unit through the
  Flutter Rust Bridge, while Kelvin remains the default for LIFX and specs that
  declare no unit. The slider label also starts at its clamped in-range value.

- **Forgetting a device forgets the spec you picked for it, in this session
  too.** The stored choice was cleared but the in-memory one was not, so a
  device re-added before a restart came back on the spec it was removed over.
- **A device name padded out to a fixed buffer reads as text.** A string field
  ends at its first NUL: `CHEF iQ` followed by `ff ff …` no longer shows as hex.
- **Rabbit Air over Bluetooth:** a disconnect while a command is still being
  written fails that command instead of raising an uncaught error.
- **Tests and CI:** two Rabbit Air crypto tests no longer fail about one run in
  256 (a fixed, OpenSSL-made datagram replaces a random IV); a direct-ATT unit
  test no longer connects to the machine's real D-Bus; the network-discovery
  job builds and requires the Rust library its hub test needs instead of
  letting it skip; `test.sh` shows a skipped spec validation instead of
  discarding the warning; the emulator-runner selftest waits for a killed
  stub to finish dying instead of reading it mid-exit as a survivor.
- **Forgetting a device forgets it, and only it.** Removing a saved Hue
  bridge now clears its pairing (username, client key, TLS pin, scheme),
  and removing any device no longer clears the pin and credentials stored
  under its old address, which DHCP may have given to another device.
- **Controls that did not do what they showed.** The Radio tab's unlock
  switch no longer warns that it changes the radio when it changes nothing;
  the number dialog pre-fills the exact reading (Send without editing sends
  the same value), and an infinite or NaN reading no longer breaks the
  screen; the garage-door slider moves while dragged; a lock's switch asks
  before any send not known to leave it locked; entity cards and raw
  writes re-read what they changed.
- **Bluetooth.** A background rediscovery no longer stops a scan the user
  just started; on Linux a direct-ATT link's MTU is no longer reported as
  512 when unknown; a notify recorder left behind by an abandoned
  subscription is detached.
- **Test tooling.** The Android phone runner no longer uninstalls the app
  (and its data) without an explicit opt-in, and puts the real app back over
  its test build afterwards, data kept, so the home-screen icon no longer
  reruns the suite (or its keychain wipe); the iOS runner warns that it
  cannot. The local coverage audit no longer accepts a leftover discovery
  report CI would reject.
- **The default spec pack installs again.** It had grown to 203 specs and
  4.8 MB, past the app's caps of 128 specs and 4 MB, so every install from
  the default URL failed as "not a valid spec-pack manifest". The caps are
  now 1024 specs and 16 MB, too many specs gets its own message, and a test
  holds the vendored pack under them.
- **Screens say what is true, found by a screenshot review.** The connected
  header scrolls with the device's controls instead of hiding its readings;
  a service the light card already draws starts folded; a slider no longer
  passes its lowest value off as the device's setting, and readings re-read
  after a write. The scan bar keeps its title (Home Assistant has its own
  icon, the rest are under More; mock mode reads "Demo"); Bluetooth off says
  so instead of "Scan failed"; the permission text names only this
  platform's permissions. The hex field refuses a paste it could only
  mangle, and its result shows above the keyboard. A Home Assistant error no
  longer points at a Tailscale tip "below" that is not there, and Clear all
  and Disconnect confirms are coloured as destructive.
  A second round: the light card keeps what the user set when it scrolls
  away and back; the demo bulb's status follows its commands, so an Off no
  longer snaps back on; a reading shown on its card folds its raw service;
  an install replacing many built-ins counts them instead of listing 203;
  Clear all is off with nothing to clear (but on when the list cannot be
  read); a bare Home Assistant hostname (`homeassistant:8123`) or
  `*.home.arpa` counts as the home network, and a public one that fails
  asks about the address and port rather than the Wi-Fi.
- **Every Apple device in the room was "Likely Nuki Smart Lock".** The Nuki
  spec declares Apple's company id, and a matched company id alone earned
  "Likely" — so every iPhone, iPad and pair of AirPods was a likely lock.
  Apple's, Microsoft's, Google's and Samsung's ids now count for nothing on
  their own (they name a platform, not a product); what counts is the
  payload prefix a spec declares, which a paired Nuki's iBeacon carries on
  Android and Linux. iOS withholds iBeacon payloads from apps, so a paired
  lock there lists as unrecognised rather than falsely likely.
- **The badge beside a long device name no longer loses its last word.** The
  name and the badge shared one line and were both cut when they did not fit
  ("Likely Nuki Smart L…"); the badge now drops whole to its own line under
  the name instead.
- **Rows no longer go "Not seen" while nothing is listening.** Stopping a
  scan, switching tabs or backgrounding the app froze nothing: the age tick
  kept counting wall time, and every row turned stale and sank in the list.
  Silence now only accrues while a scan is actually listening, and resuming
  continues each row's age from where it stood.
- **Linux: joining an existing BLE link no longer tears it down.** A second
  owner connecting to an already-connected device (a group run joining an
  open device screen) got "changed" from flutter_blue_plus_linux with no
  event, waited out the timeout, and then disconnected the link under the
  first owner. The Linux backend now answers "no change", as iOS and
  Android do; disconnecting a link that already dropped no longer waits
  35 s either.
- **Linux: a link lost during service discovery no longer wedges Bluetooth.**
  flutter_blue_plus_linux polls BlueZ for resolution with no bound while
  flutter_blue_plus holds a process-wide lock, so a device that dropped
  before BlueZ resolved it froze every later Bluetooth call until restart.
  Discovery now ends when the link drops, or after 45 s.
- **Linux: devices used before show up in scans again.** flutter_blue_plus_linux
  only reports a device when BlueZ first creates it, and bluetoothd keeps
  every device that was ever connected or paired, so from its second use on a
  device never appeared in a scan — in that run or any later one. The Linux
  backend now reports what bluetoothd hears from the devices it keeps while
  a scan runs.
- **The app reads the refreshed spec catalogue again.** Upstream #61 added
  `auto: crc8` (both cat printers) and `auto: subtract_checksum` (BIO-key
  TouchLock), moved the LED badge header into a template and BLE code tables
  from `values` to `allowed` + `labels`; the three specs using the new roles
  failed to load at all, so the cat printers fell back to the raw GATT
  browser. All are read now, and main's vendored-catalogue tests pass again.
- **A TCL Roku is a Roku again.** Both DIAL search targets were treated as
  vendor identifiers, so every Roku tied Strong with Sony and Vizio and was
  badged "Supported device", and a Chromecast or Fire TV came back a confident
  "Sony Bravia". DIAL now corroborates and never admits.
- **Sony Bravia's control screen no longer opens on an error.** The state
  poll took the Power switch's SOAP transport for an HTTP reading; each
  reading now uses its own transport, and one failing poll no longer blanks
  the rest.
- **Controls that could never do anything are gone.** A Tuya gas sensor
  opened on seven dead cards and a Yeelight cube on an empty light card —
  their readings named commands on a framing the app does not implement.
- **Wemo adoption read the device metadata too late, and gave up on it too
  easily.** `GetMetaInfo` — the read whose two fields key the passphrase
  encryption — happened at provision time, after the AP list, after the user
  had picked a network and typed a password. The spec's step order puts it
  *before* the scan, and for good reason: it is the one setup exchange with no
  workaround, and it was being asked of a device that had just been made to run
  a radio scan. A unit that answered `setup.xml` and `GetApList` but not
  `metainfo` therefore burned the whole flow and surfaced as
  `TimeoutException after 0:00:10.000000` behind generic "sending the settings
  failed" text. Connecting now reads it in the documented order and caches it
  on the session, the network picker warns when it came back empty, and the
  provision-time failure names the step and the remedy.
- **Idempotent Wemo setup reads are retried.** `GetMetaInfo` and `GetApList`
  are now attempted up to three times, two seconds apart — the spec's own
  catch-all troubleshooting entry is "genuinely try again … Wemo devices
  sometimes fail to connect and the identical sequence subsequently works".
  The metadata read that happens while connecting gets one retry rather than
  the full budget: the first ask can land before the client has settled on the
  setup AP, which is worth absorbing, but a device that is simply not answering
  should not hold the network picker for half a minute over a read that
  provisioning repeats anyway. Deliberately narrow otherwise: a SOAP Fault is a
  refusal and is never retried, and
  `ConnectHomeNetwork` (six variants, each sent twice), `GetNetworkStatus`
  (a twenty-second poll) and `CloseSetup` (best effort) already carry their
  own repetition. The gap is not zero because Wemo firmware answers a
  hammering by getting slower.

- **`MockNetworkScanService.stopScan()` did not stop the scan.** The same bug
  that was fixed in `RealNetworkScanService`, still present in the mock: the
  stop flag was read only at the top of the enumeration loop, so a stop during
  a sleep still yielded the device that sleep was waiting for, and the sleep
  *after* the loop never read it at all — the stream stayed open for a quarter
  of the scan window (two seconds at the default) after the scan was told to
  stop, so a UI that re-enables its button on stream close sat there saying
  "scanning". Every wait now races the stop, as the real service's does. This
  is the class that runs in demo mode and in every mock-mode integration suite,
  and it had 0 of 17 lines covered, which is how it survived the first fix.

- **The `network-discovery` job's coverage was collected nowhere.** The job that
  uploads coverage is the one that excludes the netdisco suites, so
  `lib/services/real_network_scan_service.dart` reported 108/169 lines while
  that job was covering 164/169 of it. Fifty-six lines on the service with the
  most elaborate harness in the repo counted as untested, a change to it looked
  like it was adding uncovered code, and improving those tests moved the number
  not at all. The job now writes `coverage/netdisco-lcov.info` and uploads it
  under a `netdisco` flag; Codecov merges the two reports.

- **`scripts/test.sh` ran `flutter test` without the environment it thought it
  was setting.** The two `LD_LIBRARY_PATH`/`DYLD_FALLBACK_LIBRARY_PATH`
  assignments ended in a line continuation that ran into a *comment*, so bash
  read them as a command of their own — setting a pair of shell variables
  nothing exported — and then ran `flutter test` unprefixed. The suites passed
  regardless, which is the tell: `test/helpers/host_rust_lib.dart` opens the
  library by relative path precisely because macOS strips `DYLD_*`. Both
  variables are gone rather than repaired; neither was ever what made it work.

- **Discovered GATT UUIDs were written in a form no spec could match.**
  `discoverServices` rendered each UUID with `Guid.toString()`, which is
  `Guid.str` — and that abbreviates a Bluetooth-base UUID to its 16-bit short
  form, so the example bulb's control service came back as `fff0`. Specs always
  write UUIDs out in full, so on real hardware every standard-base service UUID
  handed to the matcher was one that could not match the spec describing it,
  and the device fell back to raw GATT controls for no visible reason. Both
  `discoverServices` and the characteristic lookup now use `str128`, matching
  what the scan path already did and putting the whole app in one UUID
  vocabulary. (Mock mode emits 128-bit UUIDs, which is why nothing in CI ever
  caught it.)

- **iOS could never have discovered a Wi-Fi device.** Since iOS 14 an app may
  not touch a multicast address over a raw socket without
  `com.apple.developer.networking.multicast`, and there was no entitlements
  file in `ios/` at all. `NSBonjourServices` does not substitute for it: that
  key covers mDNS done through the Bonjour APIs, where `mDNSResponder`
  multicasts on the app's behalf, and this app uses neither — `multicast_dns`
  binds UDP 5353 and joins 224.0.0.251 itself, and the SSDP half sends
  M-SEARCH to 239.255.255.250 from its own socket. Both were blocked.

  Nothing said so. The sockets bound, the queries went out, the OS dropped
  them, and `scanFailureFor()` read the silence exactly as designed and told
  the user their Local Network permission might be off — pointing at a toggle
  that was already on.

  `ios/Runner/Runner.entitlements` now declares it and all three app build
  configurations reference it. Apple grants this entitlement by manual request
  rather than a checkbox, so signed device builds fail at signing until the
  request is approved and the provisioning profile reissued;
  `docs/ios-from-linux.md` covers what to file and what breaks meanwhile.
  Simulator builds, including all of CI, are unaffected — they do not sign.

- **macOS release builds lost half the Wi-Fi scan.**
  `com.apple.security.network.server` was in `DebugProfile.entitlements` but
  not `Release.entitlements`, on the reading that it belonged to the Dart VM
  service. Under the App Sandbox it is also what permits binding a listening
  socket, which is what `multicast_dns` does to join 224.0.0.251 on port 5353.
  So mDNS worked in `flutter run -d macos` and threw in a release build, which
  then discovered only what SSDP happened to find. The macOS local-network
  usage string also described only Home Assistant, though the prompt now
  fires when a user taps Scan.

- **A `--` inside an XML comment broke the Android manifest.** XML forbids it —
  it is the first half of the comment terminator — and the manifest merger fails
  the whole build with "Error parsing AndroidManifest.xml" and no line number.
  Every existing platform test passed, because the hand-rolled comment stripper
  in `test/platform/platform_config_reader.dart` just scans to the next `-->`.
  `test/platform/xml_wellformedness_test.dart` now closes that gap for the
  manifest, both plists and both entitlements files.

### Added

- **Scan tags say what the catalogue agreed on.** A tie between specs keeps
  the maker or the kind they share ("Govee light", "Supported TV") instead of
  collapsing to "Supported device".
- **The Wi-Fi tab separates printers it can drive from ones it can only
  name.** Recognised-but-not-controlled devices (office printers, NAS,
  routers) get their own section, and a row whose tap opens the device's web
  page says so. The house-ad bar now docks under the Wi-Fi tab too.
- **Controls fit the device.** TV remotes place the raw power key, discrete
  Play/Pause/Stop/Previous/Next/Record, a number pad and the colour keys
  instead of a leftover pile, and a stateless power switch the remote already
  covers is not drawn twice; a non-TV's button card is titled "Controls"; BLE
  locks say Lock/Unlock and confirm unlocking; a walking pad's verbs are drawn
  once; printers print from an editor that says "Print", not "LED image".
  A parameter whose `labels` name a `min`..`max` range (aranet4, the Aurora
  shoes' power) is offered as a labelled choice, not a bare slider.

- **Local Roomba control, with no iRobot cloud in the loop.** A robot found on
  the LAN is adopted (hold HOME until the tones, the app reads its password
  off the documented probe), remembered, and driven over its own MQTT broker:
  a hand-rolled MQTT 3.1.1 codec in Rust renders every packet from the spec,
  Dart owns only the TLS socket and the session lifecycle. Clean / Pause /
  Stop / Dock / Locate, live battery, bin and mission state pushed on the
  robot's own topic rather than polled. Two adapters ride the same controller
  for people who already have one: a `rest980` server, and Home Assistant's
  vacuum entity.
- **Saved network devices, and group control across both transports.** A Wi-Fi
  device you have opened is remembered with its identity (not just its
  address, which DHCP moves), so it opens from Saved Devices without a scan;
  automatic by-category groups and hand-made ones then run one gesture across
  BLE and network members together — "turn all the lights off" reaching a
  Kasa plug, a LIFX strip and a BLE bulb in one pass, reporting per-device
  outcomes rather than a single pass/fail.
- **Setup-mode Rabbit Air purifiers get a real device view.** A purifier
  advertising as "RabbitAirSetup" answers the cleartext command envelope —
  no key, no `ts` — so the BLE device screen now shows it instead of the raw
  GATT browser: `RabbitAirSetupInfoPanel` reads cmd 255 (Thing ID, MAC,
  Wi-Fi firmware) into an info card and polls cmd 4 every 5 s for the live
  state, decoded through the same `rabbitAirStateFields` flattening and
  entity decoding the control surface uses, rendered with a shared read-only
  `RabbitAirReadingCard` extracted from the controls panel (no toggles, no
  key prompt — there is no key yet). The advertised-name decision lives in
  exactly one place now (`DeviceScreen`): "RabbitAirSetup*" gets this view,
  anything else the spec-matched control panel, which still forks to the
  keyed BLE controls for provisioned units. The "Set up Wi-Fi" card moved
  into the new view — a user looking at a setup-mode unit is precisely the
  onboarding candidate. Read failures degrade to a retry card with the last
  good readings left on screen.
- **Rabbit Air purifiers: BLE provisioning and BLE control.** The purifier
  can now be put on the home Wi-Fi without the vendor cloud at all: a new
  setup flow (`RabbitAirSetupScreen`, reachable from the BLE device screen of
  a "RabbitAirSetup" advertiser and from the Wi-Fi adoption screen's family
  list) drives the BLE setup conversation — connect, info read (cmd 255,
  which also yields the Thing ID and Wi-Fi firmware version), the cmd 0
  network-list poll (re-polled up to 15×), join (cmd 1, echoing the chosen
  network's `security`), a freshly generated user key pushed with cmd 5
  (gated on Wi-Fi firmware v24, with a message that says so on older units),
  and leave-setup-mode (cmd 2). The key is filed under the Thing ID, so the
  LAN control path finds it by the device's mDNS hostname, and a best-effort
  watch for the unit on the LAN confirms the join (a timeout is "done,
  unconfirmed", not a failure). The transport (`RabbitAirBleClient`) frames
  each payload with the 2-byte little-endian length prefix and MTU-5 chunking
  the codec provides, writes with response, and reassembles notifications
  against the announced length under the vendor's 7 s window. A provisioned
  purifier matched over BLE gets the full control surface too: the network
  screen's Rabbit Air section was extracted into a shared
  `RabbitAirControlsPanel` parameterized by a small transport abstraction
  (`RabbitAirControlTransport` — userKey / saveUserKey / syncClock /
  nextRequestId / deviceTs / send), with the LAN implementation wrapping the
  existing UDP client and `RabbitAirBleControl` driving the same encrypted
  envelopes over GATT. Because BLE meets the purifier before its Thing ID is
  known, the BLE transport quietly probes every stored Rabbit Air key
  (`SettingsStore` grew a `readAll` for exactly this), and re-files the
  working key under the Thing ID once a cmd 255 read reveals it.
- **Rabbit Air BLE transport primitives in the Rust core.** The building
  blocks for the purifier's BLE provisioning path (the sibling of the LAN
  transport above): payload framing for the GATT command characteristic
  (2-byte little-endian payload-length prefix, then chunks of MTU - 5 bytes —
  510 at the vendor app's negotiated MTU 515, 512 before negotiation), reply
  length announcement for notification reassembly, the cleartext setup-phase
  envelope renderer (`{"id", "cmd"[, "data"]}`, no `ts`, no encryption), and
  client-side user-key generation (32 random uppercase hex characters).
  Exposed over FRB and through the `SpecCodec` abstraction
  (`rabbitAirBleFrame`, `rabbitAirBleExpectedPayloadLen`,
  `renderRabbitAirSetupEnvelope`, `rabbitAirGenerateUserKey`, plus the service
  / characteristic UUID and MTU getters); Dart owns the GATT connection, the
  accumulation loop and the 7 s response timeout.
- **The Linux desktop build has an app icon.** It was the one platform without
  one: iOS, macOS, Android and web all carried the mascot, and the GTK build
  shipped whatever generic placeholder the desktop supplies — so a running
  window was unidentifiable in a taskbar or an alt-tab switcher.
  `tool/branding/generate_icons.mjs` now emits seven flattened sizes (16–256,
  the freedesktop hicolor set) to `linux/resources/`, `linux/CMakeLists.txt`
  copies them into the bundle at `data/resources/`, and
  `linux/my_application.cc` loads them and sets the default window icon list at
  startup, before any window exists. All seven ship rather than one large one
  because a desktop picks per surface, and given only a 256 the compositor
  downscales it into the muddy taskbar icon this exists to avoid.

  The icons are loaded from the bundle rather than looked up by name through
  the icon theme, which is the GTK-idiomatic call: a theme lookup only resolves
  for an *installed* app, and this one normally runs straight out of
  `build/linux/x64/<mode>/bundle`. `scripts/verify_linux_bundle.sh` asserts each
  size arrives, since a bundle missing them builds green, starts fine, and is
  wrong only somewhere CI never looks.

  A native **Wayland** session needs one more piece, and cannot use the above:
  the protocol has no per-window icons, so the compositor matches the surface's
  `app_id` to an installed `.desktop` file instead. `linux/main.cc` therefore
  sets the process name to `APPLICATION_ID` (`ca.pigscanfly.liberatedbread`,
  which also fixes the X11 `WM_CLASS`), and the new
  `scripts/install-linux-desktop-entry.sh` installs a matching entry and the
  hicolor icons under `~/.local/share` — no root, nothing outside `$HOME`, and
  `--uninstall` to undo. It is deliberately not run by the build or by
  `run-linux.sh`: writing into a developer's desktop environment is not
  something a build should do unasked.

- **Rabbit Air purifiers (full local control over Wi-Fi).** The fourth
  network transport, after SOAP (Wemo), plain HTTP (Roku) and Kasa: the
  Rabbit Air LAN protocol is an encrypted JSON envelope — `{id, cmd, ts,
  data}` — over UDP datagrams on port 9009, AES-128-CBC under a per-device
  16-byte user key with a random IV appended to each datagram. The crypto,
  the envelope renderer and the device-clock handshake (cmd 9 `time_sync`,
  then timestamps extrapolated from the learned offset) live in the Rust core
  (`rust/src/protocol/rabbit_air.rs`, pinned against the spec's documented
  example exchange); `RabbitAirControlClient` owns the UDP socket, the
  vendor's 3-attempts/2 s retry discipline and reply matching on the echoed
  request id. The spec's whole surface renders through the existing entity
  cards: a Power switch, an Auto/Pollen/Manual mode select, a 1–5 fan-speed
  number, air-quality / filter-life / Wi-Fi-RSSI sensors, and Ionizer and
  Child Lock switches. Because the wire is encrypted, the first visit to the
  device screen asks for the 32-character user key (the vendor app reveals it
  under device page → Rename → tap the device name), validated as hex and
  stored per Thing ID in the platform keychain
  (`RabbitAirKeyStore`, the Hue credential store's precedent). Discovery
  needed nothing new: the generic mDNS enumeration already finds
  `_rabbitair._udp.local`. The tokenless plaintext mode and the TCP 9009
  variant the vendor library also documents are deliberately not implemented.
- **TP-Link Kasa smart plugs (on/off control over Wi-Fi).** The third network
  transport, after SOAP (Wemo) and plain HTTP (Roku): the Kasa local protocol
  is JSON over a raw TCP socket on port 9999, obfuscated by a trivial XOR-
  autokey cipher with 4-byte length framing. The cipher and framing live in the
  Rust core (`rust/src/protocol/kasa.rs`, under test against the canonical
  softScheck / python-kasa byte vectors); `KasaControlClient` opens the socket
  and moves bytes, and Dart's `dart:convert` flattens the `get_sysinfo` reply
  into the name→value pairs the existing entity decoder reads (as the SOAP
  client does for XML). The outlet renders as an on/off switch whose state polls
  `relay_state` — the same control shape as the Wemo plug. Discovery is a
  UDP-broadcast of the encoded `get_sysinfo` to `255.255.255.255:9999` folded
  into the Wi-Fi scan, and because Kasa devices advertise neither mDNS nor SSDP,
  the network matcher gained an honest new axis: a spec's `lan_protocols` are
  matched against the vendor protocols a device actually *answered*, a strong
  identifier where a bare open port is none. Power strips (per-outlet
  addressing) and energy metering are noted as follow-ups.
- **Sensor devices read as dashboards, not as GATT dumps.** Three changes
  that land together on anything the catalogue classes as a sensor — an
  Airthings Wave, a SensorPush, a Miflora:
  - *A readings grid.* Two or more numeric readings render as compact tiles,
    two or three abreast, instead of a scroll of full-width banners — an
    Airthings Wave Plus's radon, CO₂, VOC, temperature, humidity, pressure
    and battery are one glance now. A lone reading keeps the roomier row,
    and binary sensors keep their full-width on/off presentation.
  - *Verdict chips.* Readings whose healthy range is established carry a
    colored Good/Fair/Poor chip beside the value, because "934 ppm" answers
    a question nobody asked. Bands and their sources live in
    `core/sensor_reading_level.dart`: radon 100/150 Bq/m³ (WHO reference
    level / Airthings' own shipped defaults), CO₂ 800/1000 ppm and VOC
    250/2000 ppb (Airthings defaults), humidity 25/30/60/70 %, PM2.5 10/25
    and PM10 20/50 µg/m³ (around the WHO 2021 guidelines), battery 20/10 %.
    Quantities with no honest band — temperature, pressure — show the
    number alone, and a healthy battery keeps quiet rather than fishing for
    praise. Chips are keyed on device_class *plus unit* so a band can never
    judge a value in a unit it does not hold in, and radon is keyed on its
    unit alone — older catalogue copies mislabeled it as a VOC class, and
    Bq/m³ must never be read against a ppb band.
  - *Folded plumbing.* When a matched sensor device has readings on screen,
    the raw service cards start folded — the first screen is radon and CO₂,
    not the OAD firmware-update service. Still one tap away, and every
    other device category keeps expanded cards. Folding hides the
    characteristic widgets without disposing them (`maintainState`): their
    teardown answers with `setNotifyValue(false)` on the peripheral, with
    no reference counting, which would mute the very characteristics the
    readings above are showing live.

  With them, one logical reading declared once per variant binding (the
  shape the Airthings family spec now uses) renders once instead of once
  per binding, air-quality entities get real glyphs (radon, CO₂, VOC,
  particulates, dew point, illuminance) instead of the generic sensor dot,
  and the mock simulator demos a healthy home — it now inverts
  `value_offset` as well as `scale` (the Wave Mini's centikelvin
  temperature decoded to −251 °C before), picks sea-level pressure in
  whichever unit the spec declares, and defaults radon/CO₂/VOC to values a
  house would actually show.

- **The core can drive a device that has no GATT at all.** Everything the app
  controls today is BLE: an entity binds a characteristic, a role resolves to
  a command on it, and the command becomes bytes. A Wemo plug has none of
  that. `protocol/soap.rs` is the same job one transport over — a spec command
  becomes an HTTP request, a returned value becomes an entity reading — and
  `spec/bindings.rs` gains the network sibling of the role resolution, using
  the same role names on purpose: two tables that disagreed about what
  `switch` offers would give one device different controls depending on how it
  happened to connect.

  Deliberately no I/O. This crate has no HTTP client and wants none: it
  renders the request and reads the reply back from name→value pairs, exactly
  as the BLE path hands back the bytes somebody else read. What lives here is
  what a transport cannot work out for itself — parameter defaulting, argument
  substitution, XML escaping, and the read-back rule below.

  Two device facts drove the design, both from the Crock-Pot, and both
  invisible until you write the consumer:

  - **A heat-level picker is a `select`, and nothing here spoke that role.**
    The cooker's modes are `0`/`50`/`51`/`52` — a choice from a list, not a
    number anybody can slide between. `select_option` resolves now, with the
    option table read the way `ember-mug` already writes one, and an
    unrecognised value reads as *unknown* rather than folding into the first
    entry, which on this device would say "off" while the thing is heating.
  - **`SetCrockpotState` carries mode and cook time together.** Change one
    without sending the other back and you have cleared the timer. A resolved
    action now surfaces `read_back` — the parameters whose real value the
    client must fetch first — because it changes what the caller has to *do*,
    and a control that does not know cannot be written correctly by accident.

  `tests/network_control.rs` drives the real catalogue file end to end: five
  entities resolve, the rendered requests are diffed against the bodies the
  spec publishes, and one published `GetCrockpotState` response drives all
  four cooker controls. It also pins the trap — the cooker's state comes from
  `mode`, never from `BinaryState`, which answers `0` whatever the device is
  doing.

  And the UI half, now wired end to end. Tapping a matched Wi-Fi device whose
  spec declares controls opens a control screen instead of the details sheet:
  a toggle for the plug; for the Crock-Pot a cook-mode picker, an editable
  cook-time card and a cooked-time reading — the app's first `select` control
  on any transport. `SoapControlClient` is the transport (fetch `setup.xml`,
  resolve control URLs from the device's own service list because published
  paths move across firmware generations, POST with the exact SOAPACTION
  header, parse the reply by the spec's envelope rule, and tell a SOAP Fault
  — the device refusing — apart from the network failing). The FRB surface
  carries four calls: list a device's controls (narrowed to the model by the
  SSDP targets it answered, so a plug never grows the cooker's picker),
  render a command, render a state read, decode a reading.

  Every write that carries a `read_back` re-reads the state it depends on
  immediately before sending — not from the last refresh, because the
  cooker's own countdown moves between refreshes and sending a stale time
  rewinds it. And the read-back is mandatory, not best-effort: review on the
  spec side killed the `default: 0` that used to back each `source`
  parameter, so a send whose read-back failed now errors visibly instead of
  quietly clearing the timer (or, on a cook-time change, stopping a running
  cooker with a substituted `mode: 0`). The resolver counts a `source`
  parameter as fillable — the client knows where to fetch it — and the
  renderer enforces that it actually was. The widget test pins exactly that: picking Warm on a cooker
  with four hours on the clock sends `mode=50, time=240`, and turning off
  sends no values at all. An unrecognised mode renders as
  "Unrecognized state", never as the first option — which would read "off"
  while the thing is heating.

- **A file no test imports can no longer hide from the coverage number.**
  `flutter test --coverage` instruments only what a test reaches, so an
  unreferenced library is absent from the report rather than reported as zero —
  and therefore absent from the denominator, which means adding an entirely
  untested file to `lib/` moved coverage by nothing at all.
  `scripts/ci-coverage-audit.sh` compares the tracked `lib/` files against the
  report and fails on anything missing, in the `unit-tests` job and in
  `scripts/test.sh`. Two abstract-only files are allowlisted with their
  reasons, and the allowlist is checked in both directions.

  `lib/main.dart` was the file living in that gap — the app's own entrypoint,
  executed by nothing. `test/main_test.dart` now covers it, including the
  documented contract that a failed `RustLib.init` is logged loudly and does
  not stop the app.

- **`RealSpecCodec`'s untested half.** Four of its methods —
  `matchNetworkDevice`, `identifyStandardProfiles`, `encodeEntityValue`,
  `encodeImageFrame` — had never been executed, because every widget test
  drives the fake instead. They are thin pass-throughs to generated FFI
  functions, which is exactly the code that looks too boring to test and then
  transposes two adjacent int arguments. 57.9% to 100%.

- **The Rust crate's coverage is measured.** Roughly a third of the
  hand-written code in this project — the spec parser, the codec, the protocol
  dispatch, the mock simulator — was tested and never counted, so the reported
  figure was the Dart half only and a change that moved Rust coverage moved the
  number not at all. A `rust-coverage` job runs `cargo llvm-cov` and uploads
  under a `rust` flag, which Codecov merges with the two Dart reports. The
  first measurement: **95.6%** on hand-written code.
  `rust/src/frb_generated.rs` is ignored, on the argument already made for
  `lib/src/rust/**` — 1917 generated lines that `cargo test` covers 0.0% of,
  because the crate's own tests never cross the FFI boundary that file exists
  to implement. Left in, it reports the same crate as 72.0%.

  The job is deliberately separate from `rust` and gates nothing: that one is
  what the four native jobs wait on, and it keeps a plain `cargo test`.

- **The FFI tests rebuild the Rust core themselves.** Both ways of getting this
  wrong were silent: with no host build the suites `markTestSkipped` and the run
  is green with a quietly smaller test count, and with a *stale* one they do not
  even skip — they load the `.so` from before the edit, pass, and report on code
  that no longer exists. `test/helpers/host_rust_lib.dart` now reads cargo's own
  dep-info file (every source that went into the artifact, `include_str!`d
  vendor registries included) and runs `cargo build` when any of them is newer,
  so `flutter test` after editing `rust/src/` tests the edit. A warm target
  directory means no cargo run at all. `LIBERATED_BREAD_NO_RUST_BUILD=1` opts
  out; an explicit `LIBERATED_BREAD_RUST_LIB` is never rebuilt.

- **`scripts/ensure-rust-lib.sh`**, the one definition of "the host Rust library
  is built" — used by `scripts/test.sh`, the Claude Code session hook and CI's
  `unit-tests` job, which each had their own spelling of it. It asserts the
  artifact rather than trusting cargo's exit code: dropping `cdylib` from
  `rust/Cargo.toml`'s `crate-type`, or renaming the package, builds green while
  removing the one file every FFI-backed test opens by path.

- **CI now enforces the pins and lockfiles it documents.**
  `./scripts/ci-versions.sh --strict` runs in the gate job, so renaming a key in
  `ci.yml`'s `env:` block fails the pull request that does it instead of quietly
  sending every dev machine back to a hardcoded fallback. `cargo --locked` and
  `flutter pub get --enforce-lockfile` stop CI from silently resolving around a
  lockfile that was not updated. `scripts/ci-shellcheck.sh` additionally checks
  each script is executable and declares an interpreter — a 644 script fails
  with `Permission denied` inside whichever job invokes it, which for the
  emulator suite is forty minutes in.

- **`.github/dependabot.yml`** for the ten actions the workflows pin by major
  tag, plus the Rust crate; grouped into one pull request per ecosystem per
  week. Pub is deliberately excluded — `pubspec.lock` is pinned against a
  specific Flutter SDK, so those bumps follow a Flutter bump, by hand.

- **`workflow_dispatch` on `ci.yml`**, so a run can be started by hand on a
  branch with no pull request open — the only way to see whether a toolchain
  bump survives the four native jobs was previously to open one.

- **Every scan row says what kind of device it is.** The scan list already
  ranked results and badged them — "Ember Mug", "Likely supported", "Possibly
  Xiaomi" — but every row was drawn with the same Bluetooth glyph, so the list
  read as one shape repeated down the screen with the differences in small
  text. Rows now carry a device-type icon: light, display, sensor, motor,
  switch, lock, TV, printer, hub, vehicle, scale, and so on.

  The class comes from `device.category` in the spec catalogue, which
  `SpecIdentityDto` and `ScanMatch` now carry alongside the manufacturer, so
  adding a device or correcting its class stays a data-only refresh with no
  app change. That field is defined and populated upstream in protocol-specs;
  everything here reads it and degrades to the generic glyph where a spec
  states none, so the icons light up on the next `./scripts/update-specs.sh`
  rather than needing this and the catalogue to land together.

  The icon only ever comes from a matched spec — never from a heuristic over
  the advertised name — so a row whose icon is not the tab's generic glyph is
  one the catalogue actually placed. That is the same rule the badge already
  follows, and it is why "LEDBlue-A1B2C3" is left anonymous despite reading
  like a light: a guess drawn in the same glyph as a real match is a claim
  with its evidence stripped off, and `DeviceDescription` already says the
  true version of that.

  A category survives a tie when every tied match agrees on one, which is a
  lower bar than `namesAProduct` on purpose: a shared OUI cannot say which of
  a vendor's ten lights this is, and can still say "light". Where the tied
  matches disagree — a Xiaomi OUI covering a plant sensor and a body scale —
  the icon drops back to the generic one, the same way `label` drops back to
  "Possibly supported" when the manufacturers disagree.

  The connected-device screen now names its automatically-matched spec and
  device type as well. A user-*chosen* spec already had its own banner; an
  automatic match had nothing, so the typed controls simply appeared and the
  user was left to infer what the app had decided.

- **The device screen says who made the thing, and shows its address.** The
  IEEE and SIG registries have been vendored and searched for a while, but the
  BLE detail screen never read them: it showed a name, a status dot and a
  service count, and the MAC only by accident, when a device had no name and
  the title fell back to `Unknown (<id>)`. It now carries the address and what
  the registries make of it, and the Wi-Fi details sheet gained the `MAC` row
  its existing `Address block` row was silently drawing its conclusion from.

  The two sources stay separate rows rather than collapsing into one
  "manufacturer" line, because they answer different questions: a company ID
  is something the device put in its own advertisement, while an address block
  names whoever bought the block — frequently the radio module's vendor, which
  is why the Lutron Caséta bridge resolves to Texas Instruments. Labelling
  them apart ("Advertises as" / "Address block") is what makes showing the
  registry safe at all. Nothing new looks anything up: this is
  `describeWith` + `DeviceDescription`, already used by the scan list.

  On Apple platforms both rows are simply absent — CoreBluetooth substitutes a
  per-host UUID for the hardware address, so there is no address to show and no
  block to look up, and printing the UUID under "Address" would invite exactly
  the lookup that cannot work.
- **`scripts/update-specs.sh`** — refreshing the vendored specs is a script
  now, not a remembered `git subtree pull`. It takes a ref, and `--from` takes
  any remote including a local checkout, so a spec change can be pulled from
  the branch it is still being written on. Afterwards it asserts that every
  path `pubspec.yaml` bundles actually arrived: a pull that drops
  `registries/ieee-oui36.tsv` fails nothing at build time, it just makes the
  app quietly stop naming vendors.
- **Bottom ad banner on the scan screen** — a small dismissible house-ad bar
  pointing at the new liberatedbread.com/shop/ affiliate page (dead devices
  cheap, WeMos boards, liberation gear). Content comes from
  `https://liberatedbread.com/app/banner.json` fetched in the background, so
  the promotion can change — or be switched off — without an app-store
  release; a bundled fallback (and a cache of the last fetched config) renders
  from the first frame, so a slow or absent network never blocks anything.
  Dismissal is remembered per promotion id.
- **Wi-Fi device discovery, as a destination of its own.** Half the catalogue is
  hardware with no Bluetooth at all — bridges, plugs, printers — and a BLE scan
  could never see any of it. The new Wi-Fi tab asks over both mDNS/DNS-SD and
  SSDP, because the two do not overlap: modern local-first devices announce over
  mDNS only, while Wemo and pre-2020 Hue bridges are SSDP-only, so running one
  would silently miss half the devices. Discovery is by the generic DNS-SD
  service enumeration rather than a fixed list, so it finds hardware whose spec
  nobody has written yet. A host answering on both transports is merged into one
  row carrying what each said. Tapping one shows everything it advertised.

  Matching reuses the same `MatchConfidence` core as the BLE path, so a badge
  means the same thing on either tab: an mDNS service type or an SSDP search
  target is a vendor-specific identifier and rates Strong, while a default port
  is the network's equivalent of an OUI — port 80 says nothing about who is
  listening — and only ever ranks. A spec that declares nothing about the
  network can never match a host on it, so a BLE spec whose name prefix happens
  to prefix an mDNS instance name stays off this tab.

  Platform notes: iOS will not deliver mDNS answers for a service type absent
  from `NSBonjourServices`, and fails silently when one is missing, so the plist
  now declares them; Android needs `CHANGE_WIFI_MULTICAST_STATE` or the Wi-Fi
  driver filters multicast out to save power. A denied local-network permission
  looks exactly like an empty network from inside the app, so on Apple platforms
  that case gets its own guidance and a settings link rather than a "no devices
  found" dead end.
- **Saved devices are a top-level destination, not a footer.** They were a
  "History" section pinned below however many strangers' earbuds the last scan
  turned up. The app now has a bottom bar — Nearby, Saved, Wi-Fi — and saved
  devices get a pane with room for the address, the vendor the address block
  belongs to, and an empty state that says how devices get there.
- **The scan list leads with devices we can probably talk to.** A scan in any
  populated building returns mostly noise — earbuds, laptops, a neighbour's TV —
  and the previous list sorted purely by signal strength, so a supported device
  across the room sat below every anonymous radio on the desk. Advertised
  service UUIDs, manufacturer-data company IDs and the MAC OUI are now read at
  scan time alongside the local name, matched against the spec catalogue, and
  the results split into a **Likely supported** section above the rest, each row
  badged with what the catalogue thinks it is.

  The four signals are weighted rather than pooled, because they are not equally
  telling (`MatchConfidence` in `rust/src/api/device_api.rs` is the single source
  of that judgement, shared by the scan and post-connect matchers). A vendor
  service UUID is near proof; a name prefix or company ID is good evidence; a MAC
  OUI is a vendor, not a product, so an OUI-only match stays out of the promoted
  section and reads "Possibly Xiaomi" rather than naming a device. Apple
  platforms report a per-host CoreBluetooth UUID instead of an address, so the
  OUI signal is simply absent there and is never confused for one.

  Matching is keyed on a device's identity rather than its id, so the hundreds of
  advertisements a device emits during one scan cost a single match; only the
  identifying fields of each spec cross the FFI boundary, not the parsed
  catalogue. Demo mode's mock devices now advertise a different signal each, so
  every rung of the ladder is visible without hardware.
- **Find Device view** — a "Find device" button on the connected-device
  header opens a hot/cold locator: live RSSI polled once a second, a
  distance guess from the log-distance path-loss model (presented as a
  rough bucket, with the raw dBm readings, extremes and a sparkline shown
  alongside), and a getting-closer/farther trend. When the device can make
  itself noticeable, one-tap alert buttons appear — from the standard BLE
  Immediate Alert service (0x1802, key finders/fitness bands) or from
  spec-declared beep/blink commands (`find_me`, `blink_led`). Detection
  reads the matched spec, but the endpoints it resolves against are GATT, so
  this is BLE-only today: Wi-Fi specs would need their `http_endpoints` /
  `mqtt_topics` to cross the FFI (they currently don't) before the same
  buttons could light up for them.
- **Linux desktop target (x86-64)** — build and iterate without an emulator:
  `./scripts/run-linux.sh --mock`, committed `linux/` scaffold, a
  `verify_linux_bundle.sh` that checks the Rust library is bundled *and*
  reachable (`RUNPATH` contains `$ORIGIN/lib`), and a CI job that builds
  release without the mock define and runs the integration tests headlessly
  under Xvfb — the first integration coverage needing no emulator/simulator.
- **Structured logging** (`lib/core/log.dart`) — levelled, six fixed
  categories (`[ble]`, `[spec]`, `[ha]`, `[packs]`, `[app]`, `[ui]`),
  timestamps, an injectable sink for tests, and a warning floor in release
  builds; ~40 log points across the BLE lifecycle, HA forwarding, spec
  matching, and pack installs.
- **Enumerated command parameters** — spec `allowed` values + `labels` now
  cross the FFI boundary (`ParameterDto`) and render as a labelled dropdown
  instead of a free-range slider; mismatched labels are dropped rather than
  mispaired.
- **Platform config-audit tests** (`test/platform/`) — 35+ fast tests pinning
  the Android manifest, iOS/macOS plists, entitlements, application-identity
  consistency, and the permission_handler-iOS Podfile invariant, each failure
  message naming the user-visible breakage.
- **CI artifact verification** — `scripts/verify_apk.sh` (Rust `.so` per ABI,
  merged-manifest permissions, application id) and `scripts/verify_ios_app.sh`
  (usage-description keys, linked FRB symbols) run against every built
  artifact; Android additionally builds release/R8 with the real (non-mock)
  BLE path compiled in; iOS runs simulator integration tests; `ios/Podfile`
  is now committed.
- **Android release signing** via a gitignored `android/key.properties`,
  falling back to debug keys with a loud warning instead of silently
  producing an unpublishable APK.

- **Liberated Bread rebrand** — new Material 3 theme and palette
  (`LiberatedBreadApp` / `LiberatedBreadTheme`), regenerated platform icons, a
  `tool/branding/` pipeline (`brand.json` + `generate_icons.mjs`),
  `docs/BRANDING.md`, and `test/core/brand_test.dart` contrast checks so a
  palette change that breaks WCAG contrast fails CI.
- **E2E screenshot walkthrough** — `scripts/e2e-walkthrough.sh` +
  `scripts/e2e_shot_server.py` drive
  `integration_test/e2e_walkthrough_test.dart` through the whole app on the
  iOS Simulator, snapshotting each step; tagged `e2e` in `dart_test.yaml` and
  excluded from CI's emulator job via `--exclude-tags=e2e`.
- **Remote spec packs** — download a JSON-manifest pack of device specs at
  runtime (same-origin-only, size-capped, validated through the Rust codec
  before install): `SpecPackService`, `spec_pack_provider`, and
  `SpecPackSettingsScreen`, plus a `SettingsStore` abstraction with
  `PrefsSettingsStore` and new `http`/`path_provider`/`shared_preferences`
  dependencies.
- **Home Assistant companion mode** — register with HA's native `mobile_app`
  API and forward spec-decoded BLE readings as sensor entities: HA
  models/services/providers and `HaSettingsScreen`, `ha_url` +
  `ha_sensor_mapping` helpers, a `TailscaleSuggestionCard` with remote-access
  hints, and secure keychain/keystore token storage via
  `flutter_secure_storage` (`secure_settings_store.dart`).
- **Spec-driven typed control UI** — matched device specs render buttons,
  sliders, and decoded values instead of raw hex:
  `typed_characteristic_widget`, `typed_command_widget`,
  `decoded_value_widget`, backed by `device_spec_match_provider`,
  `spec_codec_provider`, and `real_spec_codec`; plus cargokit native-build
  wiring so `flutter build` compiles the Rust crate on every platform.
- `scripts/run-ios-device.sh`, `.github/workflows/ios-adhoc.yml`, and
  `docs/ios-from-linux.md` — build and run on a physical iPhone: locally from
  a Mac (`--list`/`--device`), or as an ad-hoc IPA built in CI for Linux-bound
  developers.
- `scripts/run-android.sh` and `scripts/run-ios.sh` — build, boot the
  emulator/simulator if needed, install, and run.
- **Platform scaffolds** — Android (`android/`) and iOS (`ios/`) folders are now
  committed. `flutter build apk` and `flutter build ios` work out of the box.
- **CI overhaul** — separate jobs for Flutter (analyze + test + format +
  Codecov), Rust (fmt + clippy + test), Android debug-APK smoke build, iOS
  simulator build on macOS, and Android emulator integration tests.
- **Test coverage** — reusable `FakeBleService` plus widget/screen tests for
  `ScanScreen`, `DeviceScreen`, `DeviceControlPanel`, `RawCharacteristicWidget`,
  a provider test for `deviceSpecsProvider`, and unit tests for `bytesToHex`,
  `normalizeUuid`, and `mapConnectionState`.
- **Integration tests** under `integration_test/` covering the mock scan →
  connect → discover flow and the error + retry path.
- `scripts/test.sh` — one-shot local CI mirror.
- `scripts/run-remote-mac.sh` — build and run on an iPhone from Linux via a
  remote Mac over SSH: rsyncs the tree, launches `flutter run` remotely, and
  auto-hot-reloads on every local save (docs/ios-from-linux.md Option C).
- `pubspec.lock` is now committed for reproducible app builds.
- `lib/core/hex.dart` — `bytesToHex` and `normalizeUuid` helpers (deduplicated
  from three call sites).
- **FRB wiring** — `flutter_rust_bridge` 2.9.0 bindings are generated and
  committed (`lib/src/rust/`, `rust/src/frb_generated.rs`). `RustLib.init()`
  runs at app startup; `MockBleService` now delegates read/write to
  `rust/src/api/mock_api.rs` with a Dart fallback when the native library
  isn't loaded. CI builds the host Rust lib before `flutter test` and checks
  the bindings are in sync with the Rust API (drift check).
- Lint additions in `analysis_options.yaml`: `cancel_subscriptions`,
  `close_sinks`, `unawaited_futures`.
- Standard Bluetooth profile controllers: Battery Service (0x180F) and
  Device Information Service (0x180A)
- Protocol error types module (`error.rs`) with `ProtocolError` and `SpecError`
- FFI API: `load_device_spec()`, `match_device_to_spec()` (returns
  `Vec<MatchResult>` with categorical match reasons), unified
  `encode_command()`/`decode_value()` that take optional `spec_yaml` and
  `service_uuid` (spec wins when both supplied), and
  `identify_standard_profiles()` for service-UUID discovery
- Protocol dispatcher (`protocol::dispatch::select_protocol`) routes
  encode/decode requests to either a YAML-driven `GenericProtocol` or a
  built-in standard profile, with content-hash spec caching
- Spec format gains `mock_default` per format field; the simulator
  consults it before the name-based heuristic
- Parse-time spec validation: rejects fixed-width fields with the wrong
  `length`, parameter `min`/`max` bounds outside the declared type,
  and inverted `min > max` bounds
- `#[serde(deny_unknown_fields)]` on the protocol-execution spec structs
  (`DeviceInfo`, `Service`, `Characteristic`, `Command`, `Parameter`,
  `FormatField`) catches typos in YAML at parse time; `DeviceSpec`,
  `Identification`, and `ParameterSet` instead sweep unrecognized keys into an
  `extensions` catch-all (see the Changed entry on spec tolerance)
- Mock simulator with smart default values per field type
- E2E architecture walkthrough documentation (`docs/WALKTHROUGH.md`)
- Build and test guide for Linux and macOS (`docs/BUILD_AND_TEST.md`)
- Expanded README with architecture diagram, setup instructions, and Rust core docs
- Initial app scaffold: project structure; the `IoTDevice` and
  `BleDiscoveredService` models; the `BleService` layer and device manager; the
  scan and device screens; and Android BLE manifest permissions plus
  iOS `Info.plist` usage descriptions

### Fixed

- **Linux desktop build failed on clang >= 20** with `identifier '_json'
  preceded by whitespace in a literal operator declaration is deprecated
  [-Werror,-Wdeprecated-literal-operator]`. Flutter's generated plugin
  scaffolding calls `apply_standard_settings()` — and therefore
  `linux/CMakeLists.txt`'s `-Werror` — on *third-party* plugin targets, so a
  deprecation warning inside the `nlohmann/json.hpp` vendored in
  `flutter_secure_storage_linux` failed the entire build. That header lives
  under `linux/flutter/ephemeral/` and is recreated by `flutter pub get`, so it
  was never a candidate for the fix. `-Werror` is now scoped to first-party
  targets; plugin targets keep `-Wall` (warnings still printed, just not fatal)
  plus a `check_cxx_compiler_flag`-probed `-Wno-deprecated-literal-operator`.
  Since `flutter build linux` hardcodes `CXX=clang++`, this hit every developer
  and CI runner whose distro had moved to clang 20 — not just clang users by
  choice.
- **Real BLE scanning tore itself down as soon as the native scan started**
  (`startScan` returns at scan *start*), so real hardware showed "No devices
  found" while the scan ran unwatched. The scan now waits for the adapter to
  actually stop, coalesces result batches (stable `discoveredAt`, no
  re-delivery of the previous scan's devices), and reports rssi/name changes
  only.
- **iOS could never scan**: with no `ios/Podfile`, permission_handler's iOS
  Bluetooth strategy is compiled out and answers every request "permanently
  denied" — before CoreBluetooth was ever reached. iOS now lets CoreBluetooth
  prompt natively and maps the adapter's `unauthorized` state to the
  permission-denied error.
- **Android 5.0–11 BLE**: the manifest declared only the API 31+ permissions;
  the legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` pair (with `maxSdkVersion="30"`)
  is now declared, so scanning no longer throws `SecurityException` on the
  older half of the supported range.
- **macOS**: `keychain-access-groups` added to both entitlements files
  (sandboxed `flutter_secure_storage` failed with `errSecMissingEntitlement`,
  so the HA token could not be stored) plus the local-network usage string.
- **Rust core**: over-length fixed-width format fields no longer panic the
  mock simulator (writes fill only the low `fixed_byte_size` bytes); a 64 KiB
  parse-time cap stops spec-controlled multi-GB allocations; the dispatch
  spec cache is bounded and shares parsed specs via `Arc`; `bool` template
  parameters encode as a single 0/1 byte; typo'd `{parameter}` template
  references are rejected at parse time instead of failing on first write.
- `ref`-after-dispose guards in the HA and spec-pack settings screens; HA
  toggle/disconnect failures are surfaced instead of silently dropped; mock
  notify timers no longer outlive `dispose()`; `openAppSettings()` failures
  are caught.
- cargokit's Linux/Windows CMake exported a pre-rebrand
  `_bundled_libraries` variable, so the Rust cdylib would silently not be
  bundled into desktop builds; `rust_builder/android` carried the pre-rebrand
  namespace.
- `e2e-walkthrough.sh` could exit 0 with zero screenshots (no shot-server
  readiness check); the shot server could hang on `simctl` and accept a stale
  PNG as fresh; `session-start.sh` leaked temp files.
- CI now installs the Android NDK the build actually uses
  (`FLUTTER_NDK_VERSION` pinned to 23.1.7779620 — Flutter 3.24.5 hardcodes it;
  installing anything else just made cargokit download this one mid-build),
  and the emulator job's disk-cleanup `rm -rf` on SDK paths is guarded against
  an unset `ANDROID_SDK_ROOT`.
- `HaSensorForwarder` recovers dropped readings when a push to Home Assistant
  fails, instead of reporting phantom success.
- `MockBleService.subscribeCharacteristic` no longer leaks the periodic
  `Timer` when the subscriber cancels without disconnecting.
- `RealBleService` now caches discovered GATT services per device, eliminating
  a redundant round-trip on every read/write/subscribe. Cache is invalidated on
  disconnect.
- `deviceSpecsProvider` distinguishes "missing asset" (silent) from "malformed
  YAML" (logged), so real errors are no longer swallowed.
- UUID normalization now handles all-zero prefixes correctly (e.g. `000000f0`)
- Mutex lock recovery at FFI boundary (prevents panic on poisoned mutex)
- Overflow guard in codec field offset calculation
- Saturating cast for u64→i64 in DTO conversion

### Changed

- **`./scripts/run*.sh` keep the repo-managed Flutter SDK on CI's pin.** When
  the run scripts use the SDK they install at `~/.flutter-sdk` and CI's
  `FLUTTER_VERSION` (in `.github/workflows/ci.yml`, surfaced by
  `scripts/ci-versions.sh`) has moved ahead of what is on disk, a run would
  otherwise fail deep inside `flutter pub get` on pubspec's Dart SDK
  constraint. `run.sh`, `run-linux.sh`, `run-android.sh` and `run-ios.sh` now
  source a shared `scripts/flutter-ensure-version.sh` that upgrades that SDK in
  place before running, so a bump in `ci.yml` no longer needs a separate
  `./scripts/setup.sh`. It is deliberately narrow: only an SDK that actually
  lives under `FLUTTER_HOME` is ever replaced — a Flutter from Homebrew,
  Android Studio, the distro, or a checkout elsewhere is left alone and only
  warned about, exactly as `setup.sh` does. A failed download leaves the
  existing SDK intact and the run continues (offline degrades to "slightly
  stale", not "cannot run"). Set `LB_FLUTTER_AUTO_UPGRADE=0` to skip the check.

- **New mascot, and a palette re-derived from it.** The 2026 logo keeps the
  loaf and the arms but swaps the ground it flexes on from turquoise to blush
  pink, and outlines the mascot in navy rather than warm brown. Because
  `brand.json` is sampled from the artwork, the palette followed:
  `teal` → `blush` (`#2FB9BF` → `#EBA1C6`), `tealDark` → `blushDeep`,
  `breadOrange` `#E8963C` → `#EF900A`, `face` `#3A2410` → `#112545`. All 43
  platform icons, the Android adaptive-icon background and the web manifest
  colours were regenerated by `tool/branding/generate_icons.mjs`. Contrast
  held: `ink` on blush is 7.60:1 and on bread orange 6.30:1, both up from the
  old 6.1:1, and `brand_test.dart` still enforces the 4.5:1 floor.
  `app_icon_mascot.svg` is gone — the new artwork was supplied as raster, so
  the committed PNG is the master and a stale vector of the old logo would
  have silently won back if the PNG were ever removed.

- **The Android emulator job stopped hanging on a settling race.** It had hung
  for its full timeout with zero Dart output while the same suites passed on
  Linux and the iOS simulator, which reads as a graphics flake and is not one:
  diffing the failing run's logcat against a passing one shows
  `FlutterRenderer: Width is zero. 0,0` in *both*, while only the failing run
  recreates `MainActivity` for a configuration change four seconds after the
  Dart VM service came up — orphaning the isolate `flutter_tools` had attached
  to, which then waited forever. It happened while the launcher and Play
  Services were still ANR-ing their way through startup. The manifest already
  declares Flutter's own `configChanges` set, so the fix is to remove the
  churn: CI now boots `aosp_atd` (Google's CI image, no launcher or Play
  Services, and faster to boot), and the test run makes two attempts each
  bounded by `ANDROID_EMULATOR_ATTEMPT_TIMEOUT` — a bound rather than a bare
  retry, because the failure hangs instead of exiting, so the step timeout
  alone left nothing to retry with. A passing retry still warns and uploads
  both attempts' logcats. That logic is a real script,
  `scripts/ci-emulator-tests.sh`, rather than an inline `script:` block:
  `android-emulator-runner` splits that input on newlines and execs each line
  as its own `/usr/bin/sh -c`, so a function body or an `if`/`fi` cannot
  parse, nothing carries between lines, and the shell is dash. The workflow
  now passes one line and the retry runs under bash — where it can also be
  exercised against stub `flutter`/`adb` binaries locally.

- **CI's toolchain pins are declared once and read once, instead of being
  grepped out of the whole workflow.** `scripts/ci-versions.sh` used to hunt
  values out of step bodies: the highest `platforms;android-NN` anywhere in
  the file, the first `targets:` line containing `-android`, packages
  recovered from `apt-get install` and its line continuations, the emulator's
  settings found by scanning forward from a marker. Every one of those could
  be tripped by a **comment** — naming an API level in prose really did change
  what developer machines installed, twice, while this file was being edited.
  Now every pinned version lives in ci.yml's top-level `env:` block, each step
  interpolates it, and the parser reads that one block and nothing else, so
  prose and configuration can no longer be confused. Output is unchanged apart
  from a new `CI_CMAKE_VERSION`, and `scripts/setup.sh` plus the session hook
  now install the matching CMake so dev machines stop hitting the same
  mid-build install CI did. GitHub does not expose the `env` context to
  `strategy:`, so the emulator's `api-level` matrix is the one repeated
  literal — `test/platform/deployment_targets_test.dart` asserts it matches
  its env key.
- **Platform SDK floors raised to what the pinned Flutter actually supports,
  and locked together by a test.** Every platform declared its floor in more
  than one file and nothing cross-checked them, so they had drifted apart in
  every direction:
  - **iOS 12.0 → 13.0** across `ios/Runner.xcodeproj`, `AppFrameworkInfo.plist`
    and the commented `ios/Podfile` platform line; the Rust core podspec went
    **11.0 → 13.0**.
  - **macOS 10.14 → 10.15**, with the macOS podspec **10.11 → 10.15**.
  - **`rust_builder` Android `compileSdkVersion` 33 → 36** (matching the app's
    `flutter.compileSdkVersion`) and **`minSdkVersion` 19 → 24** (matching the
    app's). The stale 33 also made Gradle stop mid-build to download an SDK
    platform nothing else wanted — measured at 2.5s, so the reason to fix it
    is the three-release gap against the app, not the seconds.
  - **CI installs API 36** instead of 34, which no module compiled against,
    and pins `cmake;3.22.1` alongside it — Flutter's own Gradle plugin wires a
    `CMakeLists.txt` into `:app` for its Android 15 16 KB page-size support,
    so AGP was installing CMake mid-build on every run (1.2s). Both are about
    installing the build's inputs in one visible, retryable step rather than
    having Gradle pause to accept a licence and fetch over the network.
    The emulator stays on API 34; it is a separate axis.
  - `rust_builder` no longer declares its own AGP on the buildscript classpath.
    cargokit's template pinned 7.3.0 there, which could never take effect —
    `android/settings.gradle` resolves AGP 8.6.0 first and a parent-first
    classloader means the loaded class wins — so it only fetched a second,
    ancient AGP while presenting a version number that looked authoritative.

  13.0 and 10.15 are what Flutter 3.44.8 scaffolds for a new app, so this is
  catching up to a decision the toolchain already made rather than a new one;
  the practical effect is that iOS 12 and macOS 10.14 are no longer claimed.
  New `test/platform/deployment_targets_test.dart` asserts every file
  declaring a floor agrees and that none drops below the pinned Flutter's, so
  the next bump cannot move one file and leave five behind.
- **The ad-hoc IPA workflow no longer pins its own toolchain.** It had drifted
  to Flutter 3.24.5 while CI moved to 3.44.8, so the one artifact that gets
  installed on real hardware was built with an SDK nothing else tested.
  `ios-adhoc.yml` now sources `scripts/ci-versions.sh` — the parser dev
  environments already provision from — and feeds the Flutter version and the
  iOS Rust target list out of `ci.yml` into its setup steps, so the two cannot
  diverge again. Reading it after checkout means an ad-hoc build of an older
  ref uses that ref's pins. The target list also fixes real work the old pin
  caused: it carried only `aarch64-apple-ios`, so the no-secrets simulator
  fallback made cargokit install `aarch64-apple-ios-sim` mid-build instead of
  in the cached setup step.
- **The Android emulator job got its Gradle cache and stopped building ABIs it
  cannot run.** It never used `gradle/actions/setup-gradle` (the APK job always
  had it), so it rebuilt Gradle's dependency cache every run — the same
  `flutter build apk --debug` cost ~2m40s in one job and ~5m40s here. Its
  warm-up build now also passes `--target-platform android-x64`: the AVD is
  x86_64 and the test-phase build compiles exactly x86/x86_64, while the
  warm-up had been compiling the Rust crate four times, including two arm
  targets nothing in the job could load.
- **CI's device integration tests now run as one cycle per platform, and the
  iOS simulator boots while the build runs.** On a device, every file passed
  to `flutter test` is its own kernel-compile → native build → install →
  launch cycle (~2 minutes each on the 10x-billed macOS runner, even fully
  cached); the new `integration_test/ci_all_test.dart` bundles the mock-safe
  suites so the iOS and Android jobs pay that cycle once. It initialises the
  integration-test binding itself, before the groups: the binding registers its
  end-of-run `tearDownAll` in its constructor, so leaving that to the first
  imported suite would scope the "all tests finished" hook to that suite and
  fire it between the two.
  `test/platform/integration_aggregate_test.dart` asserts both directions — a
  mock-safe suite missing from the aggregate never runs on a device, and an
  e2e-tagged one added to it would run where its host-side screenshot server is
  unreachable. The linux-desktop job still runs each file in its own process,
  so per-file isolation coverage survives. The iOS job also starts `simctl boot`
  right after checkout and only waits for it after the build, turning ~65 serial
  seconds of boot wait into overlap. Together: ~10m10s → ~7m of macOS wall
  clock on a warm run, and the emulator job sheds a cycle too.

  The iOS job's warm-up build now compiles the **test** entrypoint
  (`--target=integration_test/ci_all_test.dart`) rather than `lib/main.dart`.
  It exists to move the app build outside `flutter test`'s hardcoded
  12-minute loading window, but it was building a different Dart entrypoint
  than the tests use — so the kernel differed, Xcode relinked, and a warm run
  paid 95.7s there plus another 64.1s inside the window for largely the same
  work. Both invocations also pass `--no-pub`, since the job already ran
  `flutter pub get`. The simulator boot moved to just before that build:
  ~2 minutes of build already covers a ~65s boot twice over, and starting it
  at checkout only left a booted simulator idling through the SDK restore and
  rustup, holding memory and cycles on a 3-core runner during the CPU-bound
  part of the job.
- **Dev environment setup now follows CI instead of re-pinning it.**
  `scripts/ci-versions.sh` reads the Flutter/NDK/Android API/build-tools/FRB
  pins, the rustup target lists, the Linux desktop apt packages and the
  emulator's API level, system image and device profile out of
  `.github/workflows/ci.yml`; `scripts/setup.sh` and the Claude Code session
  hook provision from those values (each has a fallback, and a parse miss
  warns). `scripts/setup.sh` also gained the Linux desktop toolchain install
  and now creates the `liberated_bread_test` AVD from CI's exact system image
  and device profile. Both paths now compare the *installed* Flutter against
  the pin rather than accepting any SDK that exists — the session hook
  replaces a stale one, and `setup.sh` says so without touching an SDK it
  didn't install — so a `FLUTTER_VERSION` bump actually reaches dev
  environments instead of surfacing later as a Dart SDK constraint failure.
- **Claude Code web sessions can build and run Android and Linux desktop.**
  `.claude/hooks/session-start.sh` grew two auto-detected tiers on top of the
  host toolchain: the Linux desktop dependencies (wherever apt is usable) and
  the Android SDK/NDK, emulator and AVD (when `/dev/kvm` and disk allow).
  Both skip with a logged reason rather than failing the session, and can be
  forced or suppressed with `LB_SETUP_LINUX_DESKTOP` / `LB_SETUP_ANDROID`.
- Spec parsing is now tolerant of real-world protocol-docs specs: `DeviceSpec`,
  `Identification`, and `ParameterSet` dropped `deny_unknown_fields` in favor
  of a flattened `extensions` catch-all, so WiFi specs and vendor extension
  blocks parse instead of being rejected (`rust/tests/spec_tolerance.rs`
  documents the intent with vendored real specs).
- `scripts/test.sh` now mirrors CI's FRB binding drift check locally (skipped
  with a warning when the pinned codegen isn't installed).
- Migrated from the archived `serde_yaml` crate to the maintained
  `serde_yaml_ng` fork (imported under the same name via a Cargo rename).
- `MockBleService` deduplicates its two mock devices' service definitions into
  shared `_controlService` / `_batteryService` constants.
- `DeviceScreen` extracts a file-private `_CenteredProgress` widget used by the
  connecting/discovering states.
