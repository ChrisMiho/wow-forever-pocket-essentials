# Working session with Tim — 2027-01-01

Build on the device: 0.28.0 (check in game: Settings → Help)
Screenshots: `screenshots/` (name them `01-short-what.png`, `02-...` so notes can point at them)
Saved file, if Tim sends one: drop `PocketEssentials.lua` in this folder, then
`scripts/read-log.sh --report docs/01-01-tim-session`

Quick tags for scratch notes: **+** likes · **−** dislikes · **?** unsure / question · **BUG** · **IDEA** · **[shot 03]** screenshot link

---

## Likes

- overall loving it, just some gaps we need to close on ui, and other pieces that blizzard i dont think has properly supported, hes using this addon in so many spaces that i didnt intend, healing end game dungeons, and its all going great


## Dislikes

- with gamepad support, left bumper + the dpad, allolws people to target within their own party easily, Tim would like to be able to assign the Tank, to a specific dpad spot always, so that he doesnt have to guess where his tank is, can we read the role selection in game, or give tim a way to set the tank to his preferred dpad spot, so that he can develop muscle memory, if its easy to do, re-orgnaizing the whole dpad order would be great, but overall, lets just start with the tank
- Tim had to make a group, he had to manually type out invites, there was no easy way to easily add people from whispers or from group finder
- binding spells on switch controls, it still shows the xbox layout, is there anything we can do about this? i think this is a blizzard default ui thing, but maybe we can fix it
- in the quick menu, the mount icon is so small and the reset dungeon and flag this buttons are so large, can we find a better way to show this?
- the part bars, the life goes right to left, 


## Bugs / things that looked wrong

-for the quest experiemental features, these havent really been tested, but they may be useful at times, can we make a drawer in this tab, that leaves them available for users, wwho dont have experiment turned on, but, can maybe use these to fix their quest issues
- making a gear set is near impossible, the blizzard ui does not seem to allow me to navigate to all of the required fields id need to click on, and then i dont even see a save or easy way to accept, can we fix this for blizzard since they dont know what theyre doing with this yet?
- utilizing this addon on my desktop computer to help work through Tim's feedback, the problem seems to be that the bottom right corner has overlap with the party bars and the buffs, i dont recall seeing this on the rp6, but overall, i think this addon should still work the same whether im on mobile or my desktop, so we need to investigate that
- when in a group or raid, tim is noticing that if he targets someone in the party or raid, he is seeing a sort of flashing, where possibly to ui elements are colliding, hes expecting the default blizzard raid frames and our party frames to highlight when he has it targeted, but right now, it seems like its flashing as a result of potential ui elements colliding, overall, i think this is something we can address, and what i would like to build for Tim, is that when he targets a party member or raid memeber, their uinit frames are outlined in gold, but no flashing, as its distracting, and tim says thank you for fixing this, hes been putting up with it, but he says, he would really like this fixed
- Auto attacking, tim and i have both noticed, that certain classes, arent supported well, with gamepad, what we mean is, us casters, with wands, only want to wand, however, the default auto attack button, makes me use my mainhand, and to wand, i have to right bumper and then click wand, for hunter however, i only need to click auto attack, no bumper, and the game will select melee or ranged depending on my distance, is there anyway, we can make this work the same, for other classes, like hunter? so we dont have to use goofy keybindings, just to wand
- 

## Ideas / asks

-simplify the settings for the quest icons/mini map icons, the settings are nice, but a little too in-depth, but simplify it
-quest arrow doesnt always take you to the exact spot, great for turn ins, but maybe finding items not as good, need a better system for when i get to an area to collect something, the arrow doesnt just send us on a wild goose chase, finding a more graceful way to display that the player may need to look around for the item in the area, and then his other feedback is that the arrow is a bit large, by default, lets change turn it down to 90% to start
- for the new player, swapping in some text for the arrow that says this is a gather quest, you may need to look around may be a good way to navigate when the arrow doesnt take us to the perfect spot, but we'd also like the option that once the player arrives at their spot, the arrow hides itself until the player mvoes out of the zone within a certain % or something like that
- bag sorting, i like right stick as default for sorting when turned on
- with bags, tim is running into an authenticator error with the bags, but it was happening on a previous version
- simplify setup guide, tim likes idea of easy button, make sure setup fires on every new device
- tim would like to integrate the pe button into the wheel, i dont know if thats possible
- setup for quick menu page is confusing af, i know what it turns on, but the description is not user friendly for new people
- tim likes that he can tap the party icons on screen to target his teammates, but we want to keep that functionality behind a toggle, because he mostly uses the keybinds for the controller to target party memebers, he doesnt tap the screen often, but its a good feature to keep
- for the rogue ui bars, if no poison is applied to weapons, could we have a little bar under the main health bar, stating so, i want to make sure we add proper guard rails, so low level rogues dont stare at this until they have poisons, but a little reminder text would be really nice on the rogue bars
- Shaman bars - there are spells, like "Call of the ancestors", "call of the elements", and "Call of the spirits", that are trainable spells in game, that allow shamans to pull out a pre-defined set of totems, on desktop, there is a totem bar that pops up, and tim is able to click on the items within the bar, and tweak which set of totems hes on, as well as tweak the totems within that set, this is not supported in pocket essentials, and may not even be supported by gamepad for forever, can we build ui elements that would enable tim to have this QOL that exists currently on desktop with the default ui, but in the pocket essentials package
- hunter bars, im noticing that when i have over 1k arrows, that the number is going over the icon a little bit, can we make sure that no matter how many arrows i have, that number sits nicely next to its icon for that item
- On the topic of drawing things on the ui, whether it be for the health bars or for the quests/minimap, i again want to keep performance in mind, if it doesnt need to update every frame, i want to see if we can optimize anymore``
- is there a way we can add buttons to zoom in and out on the minimap, i dont mind the default, but sometimes i need to zoom in or out
- warlock frames, i like the shards counter, but can we also add reminders to create a health stone and to apply the spell stone or firestone, when available to use, i like the reminder text, also a reminder to apply demon skin or demon armor when it falls off, again, only if spell is trained and available


## Scratch (anything, in order as it comes up)

- quests -> small tweaks, auto turn in and accept works, quest markers, i think we need to discuss that one more
- The vendors tab in settings only has two options, i think this will become the new automations tab, as this is kinda waste of space
- is there anyway to bring the gearsets i make on desktop to my handheld? or do i need to remake them?
- overall, need to re-design the organziation behind the settings menu, some tabs are empty, some are overflowing with features, we need to consolidate and re-org things
- i explained to tim how to turn on in game timers, hes going to try and report back
- totem bar doesnt exist for shamana, timer sizes and everything else are perfect though, he doesnt really read the timer, but its there, and he appreciates it, its easy to read for him
