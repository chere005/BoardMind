<?php
declare(strict_types=1);

// HandsOff's deck, as it was in JestMind (core/decks/shed_tame.gd): a title, four suits (drawn in red, amber,
// green and blue) and the names of the five action cards. Data only. Tame is silly and safe for any table
// (no sex, drugs, gore or swearing). QuipMind's adult deck is not in this public app. An entry added here
// shows up as a choice; tables, clients and saved choices of a deck that is not here fall back to tame.
final class Decks {
    const DEFAULT='tame';
    const ALL=[
        'tame'=>[
            'title'=>'Get rid of your snacks before the picnic ends',
            'suits'=>['Jam','Custard','Pickle','Jelly'],
            'names'=>['block'=>'Nope','flip'=>'Boomerang','grab'=>'Splat','burn'=>'Bonfire','grab4'=>'Food Fight'],
        ],
    ];

    // A deck's name if it is one, else the default.
    static function known(mixed $tone): string {
        return is_string($tone) && isset(self::ALL[$tone]) ? $tone : self::DEFAULT;
    }

    static function deck(string $tone): array {
        return self::ALL[self::known($tone)];
    }
}
