<?php
declare(strict_types=1);
require_once __DIR__.'/decks.php';

// HandsOff: a shedding card game for 2 to 8 players. On your turn play a card from your hand onto the pile
// if it matches the top card, or draw; the first to empty their hand wins. Moved here from QuipMind, where
// it was core/shed.gd and core/shed_deck.gd; the rules, cards and decks are unchanged.
//
// Cards are ids 0-87: ids 0-79 are four suits of 20 (numbers 1-7 twice, then Block, Block, Flip, Flip,
// Grab, Grab), 80-83 are Burn (wild) and 84-87 Grab 4 (wild). Card names come from the deck (decks.php).
//
// Matching: the card's suit is the colour in force, or it is a number card with the top card's number, or
// an action card of the top card's kind. Burn and Grab 4 (wilds) fit anything (not on a debt) and name the
// new colour. Block passes over the next player. Flip reverses the way round (with two players it is a
// Block). Debt: Grab (+2) and Grab 4 add to `owed`; the next player answers with a Grab or a Grab 4 of any
// suit (the debt grows and moves on) or takes the whole debt and loses the turn. Burn names a colour, and
// up to two cards of that colour leave the hand with it. Draw: with nothing to play (or by choice) draw one
// card; if it fits it may be played at once, or kept and the turn passed. Last one: play down to one card
// and call it before the next player acts; anyone else may catch you first, and you draw 2.
//
// A position is plain data (stored as JSON in the table's file): phase lobby -> play -> over, one hand per
// seat, and the deck's theme. Every function changes it only when the move fits and says whether it did.
final class HandsOff {
    const MIN_PLAYERS=2, MAX_PLAYERS=8;
    const SUITS=4, PER_SUIT=20, NUMBERS=7, WILDS=80, CARDS=88, HAND=7;
    const BURN=2;  // cards a Burn takes out of the hand
    const CATCH=2;  // cards drawn by a player caught without calling
    const HISTORY=30;  // public events kept

    // --- the cards ---

    static function suit(int $card): int { return $card<self::WILDS ? intdiv($card,self::PER_SUIT) : -1; }

    // "number", "block", "flip", "grab", "burn" or "grab4".
    static function kind(int $card): string {
        if ($card>=self::WILDS) return $card<self::WILDS+4 ? 'burn' : 'grab4';
        $r=$card%self::PER_SUIT;
        if ($r<2*self::NUMBERS) return 'number';
        return ['block','flip','grab'][intdiv($r-2*self::NUMBERS,2)];
    }

    static function value(int $card): int { return self::kind($card)==='number' ? intdiv($card%self::PER_SUIT,2)+1 : 0; }

    static function wild(int $card): bool { return $card>=self::WILDS; }

    static function debt(int $card): int { return ['grab'=>2,'grab4'=>4][self::kind($card)]??0; }

    // The card in words: "Jam 5", "Jam Nope", "Jam Splat +2", "Bonfire", "Food Fight +4".
    static function label(string $tone, int $card, int $theme=0): string {
        $deck=Decks::deck($tone,$theme);
        $k=self::kind($card);
        $words=$k==='number' ? (string)self::value($card) : $deck['names'][$k].(['grab'=>' +2','grab4'=>' +4'][$k]??'');
        return self::wild($card) ? $words : $deck['suits'][self::suit($card)].' '.$words;
    }

    // What a client needs to draw a card: id, suit (-1 wild), kind, value, words.
    static function describe(string $tone, int $card, int $theme=0): array {
        return ['id'=>$card,'s'=>self::suit($card),'k'=>self::kind($card),'v'=>self::value($card),'n'=>self::label($tone,$card,$theme)];
    }

    // --- the table ---

    // A table waiting for players, dealing from one deck in a random theme.
    static function lobby(string $tone): array {
        return ['phase'=>'lobby','tone'=>Decks::known($tone),'theme'=>Decks::pick($tone),'hands'=>[],'stock'=>[],'pile'=>[],'colour'=>0,'owed'=>0,
            'direction'=>1,'turn'=>0,'drew'=>-1,'exposed'=>-1,'winner'=>-1,'history'=>[],'games'=>0];
    }

    // A new game for $players seats: seven cards each, the first number card from the top starts the pile,
    // and the first turn moves on one seat each game. A rematch changes the theme.
    static function deal(array &$p, int $players): bool {
        if ($players<self::MIN_PLAYERS || $players>self::MAX_PLAYERS || $p['phase']==='play') return false;
        $theme=Decks::theme($p);
        if ($p['phase']==='over') $theme=Decks::pick($p['tone'],$theme);
        $stock=self::shuffle(range(0,self::CARDS-1));
        $hands=[];
        for ($s=0;$s<$players;$s++) {
            $hand=[];
            for ($i=0;$i<self::HAND;$i++) $hand[]=array_pop($stock);
            sort($hand);
            $hands[]=$hand;
        }
        $first=count($stock)-1;
        while (self::kind($stock[$first])!=='number') $first--;
        $top=$stock[$first];
        array_splice($stock,$first,1);
        $p=['phase'=>'play','tone'=>$p['tone'],'theme'=>$theme,'hands'=>$hands,'stock'=>$stock,'pile'=>[$top],'colour'=>self::suit($top),
            'owed'=>0,'direction'=>1,'turn'=>$p['games']%$players,'drew'=>-1,'exposed'=>-1,'winner'=>-1,'history'=>[],
            'games'=>$p['games']+1];
        return true;
    }

    // Whether the card could be played now by the seat whose turn it is.
    static function canPlay(array $p, int $seat, int $card): bool {
        if ($p['phase']!=='play' || $seat!==$p['turn'] || !in_array($card,$p['hands'][$seat],true) || ($p['drew']>=0 && $card!==$p['drew'])) return false;
        $k=self::kind($card);
        if ($p['owed']>0) return $k==='grab' || $k==='grab4';
        if (self::wild($card) || self::suit($card)===$p['colour']) return true;
        $top=end($p['pile']);
        $tk=self::kind($top);
        if ($k==='number') return $tk==='number' && self::value($card)===self::value($top);
        return $k===$tk;
    }

    // The cards in the seat's hand that may be played now.
    static function playable(array $p, int $seat): array {
        if ($p['phase']!=='play' || $seat!==$p['turn']) return [];
        return array_values(array_filter($p['hands'][$seat],fn(int $c): bool => self::canPlay($p,$seat,$c)));
    }

    // Plays a card; a wild also needs $chosen, the suit 0-3 it names. A hand emptied wins.
    static function play(array &$p, int $seat, int $card, int $chosen=-1): bool {
        if (!self::canPlay($p,$seat,$card) || (self::wild($card) && ($chosen<0 || $chosen>=self::SUITS))) return false;
        $p['exposed']=-1;
        $hand=&$p['hands'][$seat];
        array_splice($hand,array_search($card,$hand,true),1);
        $p['colour']=self::wild($card) ? $chosen : self::suit($card);
        $p['owed']+=self::debt($card);
        $burned=0;
        if (self::kind($card)==='burn') {
            foreach (array_values($hand) as $c) {
                if ($burned<self::BURN && self::suit($c)===$chosen) {
                    array_splice($hand,array_search($c,$hand,true),1);
                    $p['pile'][]=$c;
                    $burned++;
                }
            }
        }
        $p['pile'][]=$card;
        self::log($p,['by'=>$seat,'what'=>'play','card'=>$card,'colour'=>$p['colour'],'n'=>$burned,'target'=>-1]);
        $p['drew']=-1;
        if (!$hand) {
            $p['winner']=$seat;
            $p['phase']='over';
            return true;
        }
        if (count($hand)===1) $p['exposed']=$seat;
        $k=self::kind($card);
        $step=1;
        if ($k==='flip') {
            $p['direction']=-$p['direction'];
            $step=count($p['hands'])===2 ? 2 : 1;
        } elseif ($k==='block') $step=2;
        self::moveOn($p,$step);
        return true;
    }

    // The turn's player takes the debt (all of it, losing the turn), or draws one card: it may be played at
    // once if it fits, else the turn passes.
    static function draw(array &$p, int $seat): bool {
        if ($p['phase']!=='play' || $seat!==$p['turn'] || $p['drew']>=0) return false;
        $p['exposed']=-1;
        if ($p['owed']>0) {
            $n=self::take($p,$seat,$p['owed']);
            $p['owed']=0;
            self::log($p,['by'=>$seat,'what'=>'take','card'=>-1,'colour'=>-1,'n'=>$n,'target'=>-1]);
            self::moveOn($p,1);
            return true;
        }
        $last=-1;
        $n=self::take($p,$seat,1,$last);
        self::log($p,['by'=>$seat,'what'=>'draw','card'=>-1,'colour'=>-1,'n'=>$n,'target'=>-1]);
        if ($n===1 && self::canPlay($p,$seat,$last)) $p['drew']=$last;
        else self::moveOn($p,1);
        return true;
    }

    // After drawing a card that fits: keep it and pass.
    static function pass(array &$p, int $seat): bool {
        if ($p['phase']!=='play' || $seat!==$p['turn'] || $p['drew']<0) return false;
        $p['exposed']=-1;
        $p['drew']=-1;
        self::log($p,['by'=>$seat,'what'=>'pass','card'=>-1,'colour'=>-1,'n'=>0,'target'=>-1]);
        self::moveOn($p,1);
        return true;
    }

    // The seat holding one card says so, before the next player acts.
    static function call(array &$p, int $seat): bool {
        if ($p['phase']!=='play' || $seat!==$p['exposed']) return false;
        $p['exposed']=-1;
        self::log($p,['by'=>$seat,'what'=>'call','card'=>-1,'colour'=>-1,'n'=>0,'target'=>-1]);
        return true;
    }

    // Another player catches the exposed one before they called: they draw CATCH cards.
    static function catch(array &$p, int $seat, int $target): bool {
        if ($p['phase']!=='play' || $target!==$p['exposed'] || $seat===$target || $seat<0 || $seat>=count($p['hands'])) return false;
        $p['exposed']=-1;
        $n=self::take($p,$target,self::CATCH);
        self::log($p,['by'=>$seat,'what'=>'catch','card'=>-1,'colour'=>-1,'n'=>$n,'target'=>$target]);
        return true;
    }

    // Past a player who is not responding: they take the debt, or draw one card, and the turn passes. A
    // player who has already drawn a card that fits keeps it and passes.
    static function skip(array &$p): bool {
        if ($p['phase']!=='play') return false;
        if ($p['drew']>=0) return self::pass($p,$p['turn']);
        $p['exposed']=-1;
        $n=self::take($p,$p['turn'],$p['owed']>0 ? $p['owed'] : 1);
        $p['owed']=0;
        self::log($p,['by'=>$p['turn'],'what'=>'skip','card'=>-1,'colour'=>-1,'n'=>$n,'target'=>-1]);
        self::moveOn($p,1);
        return true;
    }

    // One move as clients send it: "play:<card>" or "play:<card>:<colour>", "draw", "pass", "call",
    // "catch:<seat>". Anything else does nothing.
    static function move(array &$p, int $seat, string $move): bool {
        if (!preg_match('/^(play|draw|pass|call|catch)(?::([0-9]{1,2}))?(?::([0-3]))?$/D',$move,$m)) return false;
        $a=isset($m[2]) && $m[2]!=='' ? (int)$m[2] : -1;
        $b=isset($m[3]) && $m[3]!=='' ? (int)$m[3] : -1;
        return match ($m[1]) {
            'play'=>self::play($p,$seat,$a,$b),
            'draw'=>self::draw($p,$seat),
            'pass'=>self::pass($p,$seat),
            'call'=>self::call($p,$seat),
            'catch'=>self::catch($p,$seat,$a),
        };
    }

    // A seat joins the waiting room or, between games, the next game.
    static function seat(array &$p): bool {
        if ($p['phase']==='play' || count($p['hands'])>=self::MAX_PLAYERS) return false;
        $p['hands'][]=[];
        return true;
    }

    // A seat leaves; only in the waiting room.
    static function unseat(array &$p, int $seat): bool {
        if ($p['phase']!=='lobby' || $seat<0 || $seat>=count($p['hands'])) return false;
        array_splice($p['hands'],$seat,1);
        return true;
    }

    // The seat $steps places on from $from in the direction of play.
    static function after(array $p, int $from, int $steps=1): int {
        $n=count($p['hands']);
        return (($from+$steps*$p['direction'])%$n+$n)%$n;
    }

    // One public event in words, with the seats' names.
    static function event(array $p, array $e, array $names): string {
        $who=$names[$e['by']]??'A player';
        $theme=Decks::theme($p);
        switch ($e['what']) {
            case 'play':
                $words=self::label($p['tone'],$e['card'],$theme);
                if (self::wild($e['card'])) $words.=' ('.Decks::deck($p['tone'],$theme)['suits'][$e['colour']].')';
                if ($e['n']>0) $words.=', burned '.$e['n'];
                return "$who played $words.";
            case 'draw': return $e['n']>0 ? "$who drew a card." : "$who could not draw.";
            case 'take': return "$who took {$e['n']} cards.";
            case 'pass': return "$who kept the card and passed.";
            case 'call': return "$who called the last card.";
            case 'catch': return "$who caught ".($names[$e['target']]??'a player').": {$e['n']} cards.";
        }
        return "$who was passed over: {$e['n']} cards.";
    }

    // ---

    // Moves $n cards from the stock to a hand, refilling the stock from the pile under the top card when it
    // runs out. Returns how many came; $last is the latest card taken.
    private static function take(array &$p, int $seat, int $n, int &$last=-1): int {
        $got=0;
        for ($i=0;$i<$n;$i++) {
            if (!$p['stock'] && count($p['pile'])>1) {
                $top=array_pop($p['pile']);
                $p['stock']=self::shuffle($p['pile']);
                $p['pile']=[$top];
            }
            if (!$p['stock']) break;
            $last=array_pop($p['stock']);
            $p['hands'][$seat][]=$last;
            $got++;
        }
        sort($p['hands'][$seat]);
        return $got;
    }

    private static function moveOn(array &$p, int $steps): void {
        $p['turn']=self::after($p,$p['turn'],$steps);
        $p['drew']=-1;
    }

    private static function log(array &$p, array $entry): void {
        $p['history'][]=$entry;
        if (count($p['history'])>self::HISTORY) array_shift($p['history']);
    }

    private static function shuffle(array $cards): array {
        $cards=array_values($cards);
        for ($i=count($cards)-1;$i>0;$i--) {
            $j=random_int(0,$i);
            [$cards[$i],$cards[$j]]=[$cards[$j],$cards[$i]];
        }
        return $cards;
    }
}
