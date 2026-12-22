<?php
declare(strict_types=1);

// HandsOff's deck: themes, each a title, four suits (drawn in red, amber, green and blue) and the names of the
// five action cards; a table is dealt in one of them. Theme 0 is the deck as it was in JestMind
// (core/decks/shed_tame.gd). Data only. Tame is silly and safe for any table
// (no sex, drugs, gore or swearing). QuipMind's adult deck is not in this public app. An entry added here
// shows up as a choice; tables, clients and saved choices of a deck that is not here fall back to tame.
final class Decks {
    const DEFAULT='tame';
    const ALL=[
        'tame'=>[
            [
                'title'=>'Get rid of your snacks before the picnic ends',
                'suits'=>['Jam','Custard','Pickle','Jelly'],
                'names'=>['block'=>'Nope','flip'=>'Boomerang','grab'=>'Splat','burn'=>'Bonfire','grab4'=>'Food Fight'],
            ],
            [
                'title'=>'Empty your wheelbarrow before the rain comes',
                'suits'=>['Tomato','Marigold','Cabbage','Bluebell'],
                'names'=>['block'=>'Scarecrow','flip'=>'Windmill','grab'=>'Weeds','burn'=>'Compost Heap','grab4'=>'Mole Hills'],
            ],
            [
                'title'=>'Unload your rocket before lift-off',
                'suits'=>['Mars','Saturn','Alien','Neptune'],
                'names'=>['block'=>'Force Field','flip'=>'Orbit','grab'=>'Asteroids','burn'=>'Supernova','grab4'=>'Meteor Shower'],
            ],
            [
                'title'=>'Lighten the ship before the storm hits',
                'suits'=>['Crab','Starfish','Seaweed','Whale'],
                'names'=>['block'=>'Anchor','flip'=>'Whirlpool','grab'=>'Barnacles','burn'=>'Kraken','grab4'=>'Tidal Wave'],
            ],
            [
                'title'=>'Sell your bakes before the shop shuts',
                'suits'=>['Cherry','Honey','Lime','Blueberry'],
                'names'=>['block'=>'Burnt Crust','flip'=>'Pancake Flip','grab'=>'Crumbs','burn'=>'Oven Fire','grab4'=>'Sprinkle Storm'],
            ],
            [
                'title'=>'Get the animals home before the zoo closes',
                'suits'=>['Parrot','Lion','Frog','Peacock'],
                'names'=>['block'=>'Nap Time','flip'=>'About Turn','grab'=>'Banana Peel','burn'=>'Zookeeper','grab4'=>'Great Escape'],
            ],
        ],
    ];

    // A deck's name if it is one, else the default.
    static function known(mixed $tone): string {
        return is_string($tone) && isset(self::ALL[$tone]) ? $tone : self::DEFAULT;
    }

    // One theme of a deck; a theme it does not have gives theme 0.
    static function deck(string $tone, int $theme=0): array {
        $themes=self::ALL[self::known($tone)];
        return $themes[$theme]??$themes[0];
    }

    // The theme a saved table is in: its 'theme' when the deck has it, else 0 (a table from before themes, a theme since
    // removed, a damaged file).
    static function theme(array $p): int {
        $t=$p['theme']??0;
        return is_int($t) && $t>=0 && $t<self::themes((string)($p['tone']??'')) ? $t : 0;
    }

    // How many themes a deck has.
    static function themes(string $tone): int {
        return count(self::ALL[self::known($tone)]);
    }

    // A random theme, never $not when there is another. BOARDMIND_THEME set to a number picks that one (tests).
    static function pick(string $tone, int $not=-1): int {
        $n=self::themes($tone);
        $pinned=getenv('BOARDMIND_THEME');
        if (is_string($pinned) && ctype_digit($pinned)) return (int)$pinned<$n ? (int)$pinned : 0;
        if ($n<2 || $not<0 || $not>=$n) return random_int(0,$n-1);
        $theme=random_int(0,$n-2);
        return $theme<$not ? $theme : $theme+1;
    }
}
