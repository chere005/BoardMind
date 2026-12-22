<?php
// HandsOff's rules, cards, decks and AI (server/handsoff.php, decks.php, computer.php), ported with the game
// from QuipMind's tests/shed.gd. What each seat may see through the website is in tests/handsoff-api.php.
// Run: php tests/handsoff.php   (exit code 0 only if every check passes)
declare(strict_types=1);
require __DIR__.'/../server/chess.php';
require __DIR__.'/../server/mancala.php';
require __DIR__.'/../server/backgammon.php';
require __DIR__.'/../server/computer.php';
require __DIR__.'/../server/handsoff.php';

putenv('BOARDMIND_THEME=0');  // the picnic, whose words the checks below use
$failed=0;
function check(string $label, bool $ok): void {
    global $failed;
    echo ($ok?'ok    ':'FAIL  ').$label."\n";
    if (!$ok) $failed++;
}

// Card ids: number v (1-7) of a suit 0-3, Block, Flip, Grab, Burn and Grab 4; $t picks one of the twins.
function num(int $suit, int $v, int $t=0): int { return $suit*20+($v-1)*2+$t; }
function blk(int $suit, int $t=0): int { return $suit*20+14+$t; }
function flp(int $suit, int $t=0): int { return $suit*20+16+$t; }
function grb(int $suit, int $t=0): int { return $suit*20+18+$t; }
function brn(int $t=0): int { return 80+$t; }
function gr4(int $t=0): int { return 84+$t; }

function started(int $n, string $tone='tame'): array {
    $p=HandsOff::lobby($tone);
    for ($i=0;$i<$n;$i++) HandsOff::seat($p);
    HandsOff::deal($p,$n);
    return $p;
}

// A game with $hands[i] in each seat, $top on the pile (its suit the colour), seat $turn to move.
function fixed(array $hands, int $top, int $turn=0): array {
    $p=started(count($hands));
    $used=[$top];
    foreach ($hands as $i=>$hand) {
        sort($hand);
        $p['hands'][$i]=$hand;
        $used=array_merge($used,$hand);
    }
    $p['stock']=array_values(array_diff(range(0,87),$used));
    shuffle($p['stock']);
    $p['pile']=[$top];
    $p['colour']=HandsOff::suit($top);
    $p['turn']=$turn;
    $p['direction']=1;
    $p['owed']=0;
    $p['drew']=-1;
    $p['exposed']=-1;
    return $p;
}

// Every card in the game, sorted: it must always be the whole deck.
function all(array $p): array {
    $all=array_merge($p['stock'],$p['pile'],...$p['hands']);
    sort($all);
    return $all;
}
function lastEvent(array $p): array { return end($p['history']); }
function count_of(array $a, int $x): int { return count(array_keys($a,$x,true)); }

// --- the cards and decks ---
$kinds=[];
foreach (range(0,87) as $c) $kinds[HandsOff::kind($c)]=($kinds[HandsOff::kind($c)]??0)+1;
check('88 cards: 56 numbers, 8 Block, 8 Flip, 8 Grab, 4 Burn, 4 Grab 4',HandsOff::CARDS===88 && $kinds===['number'=>56,'block'=>8,'flip'=>8,'grab'=>8,'burn'=>4,'grab4'=>4]);
$perSuit=[0,0,0,0];
$numbers=[];
foreach (range(0,87) as $c) {
    if (HandsOff::suit($c)>=0) $perSuit[HandsOff::suit($c)]++;
    if (HandsOff::kind($c)==='number') $numbers[HandsOff::suit($c).'.'.HandsOff::value($c)]=($numbers[HandsOff::suit($c).'.'.HandsOff::value($c)]??0)+1;
}
check('20 cards in each suit, each number 1-7 twice in each',$perSuit===[20,20,20,20] && count($numbers)===28 && array_unique($numbers)===[array_key_first($numbers)=>2]);
check('a wild has no suit, a Grab is worth 2 and a Grab 4 is worth 4',HandsOff::suit(brn())===-1 && HandsOff::wild(gr4()) && HandsOff::debt(grb(1))===2 && HandsOff::debt(gr4())===4 && HandsOff::debt(num(0,3))===0 && HandsOff::value(num(2,5,1))===5);
$children='/\b(kids?|child|children|babys?|babies|teens?|teenagers?|toddlers?|schools?|underage)\b/';
$rude='/\b(sex|drugs?|cocaine|blood|gore|fuck\w*|shit\w*|damn\w*|weed|piss)\b/';
$marks=['u'.'no','cl'.'ue','cl'.'ue'.'do','jack'.'box','pie'.' face'];  // other games' names, kept out of the source as words
$borrowed='/\b('.implode('|',$marks).'|wild|skip|reverse|draw)\b/';
$shared=['title'=>[],'suit'=>[],'action name'=>[]];
foreach (array_keys(Decks::ALL) as $tone) {
    for ($theme=0;$theme<Decks::themes($tone);$theme++) {
        $deck=Decks::deck($tone,$theme);
        $shared['title'][]=$deck['title'];
        array_push($shared['suit'],...$deck['suits']);
        array_push($shared['action name'],...array_values($deck['names']));
        $names=array_values(array_unique(array_map(fn(int $c): string => HandsOff::label($tone,$c,$theme),range(0,87))));
        $words=strtolower(implode(' ',$deck['suits']).' '.implode(' ',$names).' '.$deck['title']);
        check("HandsOff $tone $theme: four different suits, a title and 42 different card names",count($deck['suits'])===4 && count(array_unique($deck['suits']))===4 && $deck['title']!=='' && count($names)===42);
        $kinds=array_keys($deck['names']);
        sort($kinds);
        $plain=fn($w): bool => is_string($w) && $w!=='' && trim($w)===$w;
        check("HandsOff $tone $theme: a name for each of the five action cards, and suits of one word each",$kinds===['block','burn','flip','grab','grab4'] && count(array_filter($deck['names'],$plain))===5 && count(array_filter($deck['suits'],fn($w): bool => $plain($w) && !str_contains($w,' ')))===4);
        check("HandsOff $tone $theme: nothing about children".($tone==='tame'?', sex, drugs, gore or swearing':''),!preg_match($children,$words) && ($tone!=='tame' || !preg_match($rude,$words)));
        check("HandsOff $tone $theme: no trademark and no card name from another game",!preg_match($borrowed,$words));
    }
}
foreach ($shared as $what=>$all) check("no two themes share a $what",count($all)===count(array_unique($all)));
check('tame has six themes, the picnic first, and a theme it lacks is the picnic',Decks::themes('tame')===6 && Decks::deck('tame')['suits'][0]==='Jam' && Decks::deck('tame',6)===Decks::deck('tame') && Decks::deck('tame',-1)===Decks::deck('tame'));
check('a saved table reads as its theme, and as the picnic without one, with one the deck lacks or with a damaged one',Decks::theme(['tone'=>'tame','theme'=>3])===3 && Decks::theme(['tone'=>'tame'])===0 && Decks::theme(['tone'=>'tame','theme'=>6])===0 && Decks::theme(['tone'=>'tame','theme'=>-1])===0 && Decks::theme(['tone'=>'tame','theme'=>'3'])===0 && Decks::theme(['tone'=>'tame','theme'=>[]])===0 && Decks::theme(['theme'=>2])===2);
check('only the tame deck ships, and a saved sick choice falls back to it',array_keys(Decks::ALL)===['tame'] && Decks::known('sick')==='tame');
check('tame is the default and an unknown deck falls back to it',Decks::known('nope')==='tame' && Decks::known(null)==='tame' && HandsOff::lobby('x')['tone']==='tame');
check('a card reads in words',HandsOff::label('tame',num(0,5))==='Jam 5' && HandsOff::label('tame',grb(1))==='Custard Splat +2' && HandsOff::label('tame',gr4())==='Food Fight +4' && HandsOff::label('tame',brn())==='Bonfire');
check('a card is described for drawing',HandsOff::describe('tame',num(1,3))===['id'=>num(1,3),'s'=>1,'k'=>'number','v'=>3,'n'=>'Custard 3']);

// --- themes ---
check('BOARDMIND_THEME pins the theme',Decks::pick('tame')===0 && Decks::pick('tame',0)===0);
putenv('BOARDMIND_THEME=4');
check('to whichever number it is set',Decks::pick('tame')===4 && HandsOff::lobby('tame')['theme']===4);
putenv('BOARDMIND_THEME');
$seen=[];
$other=[];
for ($i=0;$i<600;$i++) {
    $seen[Decks::pick('tame')]=true;
    $other[Decks::pick('tame',2)]=true;
}
ksort($seen);
ksort($other);
check('unpinned, every theme comes up',array_keys($seen)===[0,1,2,3,4,5]);
check('and never the one excluded',array_keys($other)===[0,1,3,4,5]);
$kept=true;
$changed=true;
for ($i=0;$i<50;$i++) {
    $p=HandsOff::lobby('tame');
    $theme=$p['theme'];
    HandsOff::seat($p);
    HandsOff::seat($p);
    HandsOff::deal($p,2);
    $kept=$kept && $p['theme']===$theme;
    $p['phase']='over';
    HandsOff::deal($p,2);
    $changed=$changed && $p['theme']!==$theme && $p['theme']>=0 && $p['theme']<6;
}
check("the first deal keeps the waiting room's theme",$kept);
check('a rematch changes it',$changed);
putenv('BOARDMIND_THEME=0');
$p=fixed([[brn(),num(2,1),num(2,2)],[num(0,1)]],num(0,3));
HandsOff::play($p,0,brn(),2);
$old=$p;
unset($old['theme']);
check('a position without a theme reads as theme 0',HandsOff::event($old,lastEvent($old),['Ann','Bo'])==='Ann played Bonfire (Pickle), burned 2.');
$p['theme']=1;
check("a theme's words are used in the log and on the cards",HandsOff::event($p,lastEvent($p),['Ann','Bo'])==='Ann played Compost Heap (Cabbage), burned 2.' && HandsOff::describe('tame',num(1,3),1)['n']==='Marigold 3');
$old['phase']='over';
putenv('BOARDMIND_THEME');
HandsOff::deal($old,2);
check('and its rematch leaves theme 0',$old['theme']>0);
putenv('BOARDMIND_THEME=0');

// --- dealing and seats ---
$good=true;
for ($n=2;$n<=8;$n++) {
    $p=started($n);
    $good=$good && $p['phase']==='play' && array_map('count',$p['hands'])===array_fill(0,$n,7) && count($p['pile'])===1 && HandsOff::kind($p['pile'][0])==='number'
        && $p['colour']===HandsOff::suit($p['pile'][0]) && count($p['stock'])===88-7*$n-1 && all($p)===range(0,87) && $p['owed']===0 && $p['exposed']===-1 && $p['direction']===1;
}
check('2 to 8 players get 7 cards each, a number card starts the pile, no card is lost',$good);
$p=HandsOff::lobby('tame');
HandsOff::seat($p);
check('one player cannot start',!HandsOff::deal($p,1) && $p['phase']==='lobby');
for ($i=2;$i<=8;$i++) HandsOff::seat($p);
check('eight fit and a ninth is refused',count($p['hands'])===8 && !HandsOff::seat($p));
HandsOff::deal($p,8);
check('nobody joins mid-game, and a game in play is not dealt again',!HandsOff::seat($p) && !HandsOff::deal($p,8) && !HandsOff::unseat($p,1));
$first=$p['turn'];
$p['phase']='over';
HandsOff::deal($p,8);
check('the first turn rotates between games',$p['turn']===($first+1)%8 && $p['phase']==='play');
$p=HandsOff::lobby('tame');
foreach ([1,2,3] as $i) HandsOff::seat($p);
check('a seat can leave the waiting room',HandsOff::unseat($p,0) && count($p['hands'])===2);

// --- matching ---
$p=fixed([[num(0,5),num(1,5),num(1,2),num(2,7),blk(1)],[num(0,1)],[num(0,2)]],num(0,3));
check('a card of the colour fits; another suit and number does not',HandsOff::canPlay($p,0,num(0,5)) && !HandsOff::canPlay($p,0,num(1,5)) && !HandsOff::canPlay($p,0,num(1,2)) && !HandsOff::canPlay($p,0,num(2,7)));
$p['pile']=[num(2,5)];
$p['colour']=2;
check('the same number in another suit fits, and so does the colour',HandsOff::canPlay($p,0,num(1,5)) && HandsOff::canPlay($p,0,num(0,5)) && HandsOff::canPlay($p,0,num(2,7)) && !HandsOff::canPlay($p,0,num(1,2)));
check('an action card does not fit a number of another suit',!HandsOff::canPlay($p,0,blk(1)));
HandsOff::play($p,1,num(0,1));
check('a move out of turn does nothing',$p['turn']===0 && count($p['hands'][1])===1);
HandsOff::play($p,0,num(1,2));
check('a card that does not fit does nothing',$p['turn']===0 && count($p['pile'])===1);
HandsOff::play($p,0,num(1,5));
check('a number match plays: the colour becomes its suit and the turn passes',$p['turn']===1 && $p['colour']===1 && end($p['pile'])===num(1,5) && count($p['hands'][0])===4);
$p['pile']=[blk(0)];
$p['colour']=0;
$p['turn']=0;
check('an action card fits another of its kind in any suit',HandsOff::canPlay($p,0,blk(1)) && !HandsOff::canPlay($p,0,num(2,7)));
$p['pile']=[brn()];
$p['colour']=3;
check('after a wild only the colour it named fits',!HandsOff::canPlay($p,0,num(1,2)) && !HandsOff::canPlay($p,0,blk(1)));
$p['colour']=1;
check('and that colour does',HandsOff::canPlay($p,0,num(1,2)) && HandsOff::canPlay($p,0,blk(1)));
check('playable lists only the cards that fit, and only for the seat to move',HandsOff::playable($p,0)===[num(1,2),blk(1)] && HandsOff::playable($p,1)===[]);

// --- action cards ---
$p=fixed([[blk(0),num(0,2),flp(0),num(0,6)],[num(0,1)],[num(0,4)],[num(0,7)]],num(0,3));
HandsOff::play($p,0,blk(0));
check('Block passes over the next player',$p['turn']===2 && $p['direction']===1);
$p=fixed([[flp(0),num(0,2),num(0,6)],[num(0,1)],[num(0,4)],[num(0,7),num(0,5)]],num(0,3));
HandsOff::play($p,0,flp(0));
check('Flip reverses the way round: the turn goes to the player before',$p['direction']===-1 && $p['turn']===3);
HandsOff::play($p,3,num(0,7));
check('and the turn keeps going that way',$p['turn']===2);
$p=fixed([[flp(0),num(0,2),num(0,6)],[num(0,1),num(0,5)]],num(0,3));
HandsOff::play($p,0,flp(0));
check('with two players Flip is a Block: the same player goes again',$p['turn']===0 && $p['direction']===-1);
$p=fixed([[blk(1),num(0,2)],[num(0,1)],[num(0,4)]],blk(0));
check('Block in another suit plays on a Block, and the colour follows the card',HandsOff::play($p,0,blk(1)) && $p['turn']===2 && $p['colour']===1);

// --- debt ---
$p=fixed([[grb(0),num(0,2)],[num(0,1),grb(2),num(3,3)],[gr4(),num(3,4)],[num(1,1),num(1,2)]],num(0,3));
HandsOff::play($p,0,grb(0));
check('Grab adds 2 to the debt and moves on',$p['owed']===2 && $p['turn']===1);
check('under a debt only a Grab or Grab 4 fits, whatever its suit',!HandsOff::canPlay($p,1,num(0,1)) && HandsOff::canPlay($p,1,grb(2)) && !HandsOff::canPlay($p,1,num(3,3)));
HandsOff::play($p,1,grb(2));
check('a Grab on a Grab grows the debt and passes it on',$p['owed']===4 && $p['turn']===2 && $p['colour']===2);
HandsOff::play($p,2,gr4());
check('a Grab 4 without a colour does nothing',$p['owed']===4 && $p['turn']===2);
HandsOff::play($p,2,gr4(),3);
check('a Grab 4 with one adds 4 and names the colour',$p['owed']===8 && $p['turn']===3 && $p['colour']===3 && count($p['hands'][2])===1);
$before=count($p['hands'][3]);
$stock=count($p['stock']);
HandsOff::draw($p,3);
check('a player with no answer takes the whole debt and loses the turn',count($p['hands'][3])===$before+8 && $p['owed']===0 && $p['turn']===0 && count($p['stock'])===$stock-8);
check('what was taken is in the log, and no card is lost',lastEvent($p)['what']==='take' && lastEvent($p)['n']===8 && all($p)===range(0,87));
$p=fixed([[grb(0),num(0,2)],[num(0,1)],[num(0,4)]],num(0,3));
HandsOff::move($p,0,'play:'.grb(0));
HandsOff::move($p,1,'draw');
check('the draw move pays the debt',count($p['hands'][1])===3 && $p['turn']===2 && $p['owed']===0);
$p=fixed([[grb(0),num(0,2)],[num(0,1)],[num(0,4)]],num(0,3));
$p['stock']=[5];
HandsOff::play($p,0,grb(0));
$p['owed']=4;
HandsOff::draw($p,1);
check('a debt larger than the stock and the pile under the top card is paid as far as it goes',count($p['hands'][1])===3 && $p['stock']===[] && $p['pile']===[grb(0)] && $p['turn']===2 && $p['owed']===0);
$p=fixed([[grb(0),num(0,2)],[brn(),num(3,5)],[num(0,4)]],num(0,3));
HandsOff::play($p,0,grb(0));
HandsOff::play($p,1,brn(),0);
check('a Burn cannot answer a debt',$p['owed']===2 && $p['turn']===1);

// --- Burn ---
$p=fixed([[brn(),num(2,1),num(2,3),num(2,5),num(1,2)],[num(0,1)],[num(0,4)]],num(0,3));
HandsOff::play($p,0,brn());
check('a Burn needs a colour',$p['turn']===0 && count($p['hands'][0])===5);
HandsOff::play($p,0,brn(),2);
$left=$p['hands'][0];
check('a Burn names the colour and takes two cards of it out of the hand',$p['colour']===2 && count($left)===2 && count_of($left,num(2,5))===1 && count_of($left,num(1,2))===1 && $p['turn']===1);
check('the burned cards go under the Burn, which stays on top',count($p['pile'])===4 && end($p['pile'])===brn() && lastEvent($p)['n']===2 && all($p)===range(0,87));
$p=fixed([[brn(),num(2,1)],[num(0,1)],[num(0,4)]],num(0,3));
HandsOff::play($p,0,brn(),2);
check('a Burn that empties the hand wins',$p['phase']==='over' && $p['winner']===0);
$p=fixed([[brn(),num(1,2),num(1,4)],[num(0,1)],[num(0,4)]],num(0,3));
HandsOff::play($p,0,brn(),2);
check('naming a colour not held burns nothing',count($p['hands'][0])===2 && lastEvent($p)['n']===0);

// --- drawing ---
$p=fixed([[num(1,2),num(2,4)],[num(0,1)],[num(0,4)]],num(0,3));
$p['stock']=[num(3,1),num(2,6),num(0,6)];
HandsOff::draw($p,0);
check('a drawn card that fits waits to be played',$p['turn']===0 && $p['drew']===num(0,6) && count($p['hands'][0])===3 && HandsOff::canPlay($p,0,num(0,6)) && !HandsOff::canPlay($p,0,num(2,4)));
check('and only that card: drawing again does nothing',!HandsOff::draw($p,0) && count($p['hands'][0])===3 && $p['turn']===0);
HandsOff::pass($p,0);
check('keeping it passes the turn',$p['turn']===1 && $p['drew']===-1 && count($p['hands'][0])===3);
$p['turn']=0;
$p['stock']=[num(3,6),num(3,7)];
$p['pile']=[num(0,3)];
$p['colour']=0;
HandsOff::draw($p,0);
check('a drawn card that does not fit ends the turn',$p['turn']===1 && $p['drew']===-1 && count($p['hands'][0])===4);
check('a pass with nothing drawn does nothing',!HandsOff::pass($p,1) && $p['turn']===1);
$p=fixed([[num(2,4)],[num(0,1),num(0,5)],[num(0,4)]],num(0,3),1);
$p['stock']=[num(0,6)];
HandsOff::move($p,1,'draw');
check('the draw move draws',$p['drew']===num(0,6) && count($p['hands'][1])===3);
HandsOff::move($p,1,'play:'.num(0,6));
check('and the drawn card plays',end($p['pile'])===num(0,6) && $p['turn']===2 && $p['drew']===-1);
$p=fixed([[num(2,4)],[num(0,1)],[num(0,4)]],num(0,3));
$p['stock']=[];
$p['pile']=[num(1,1),num(1,2),num(1,3),num(0,3)];
HandsOff::draw($p,0);
check('an empty stock is made again from the pile under the top card',$p['pile']===[num(0,3)] && count($p['hands'][0])===2 && count($p['stock'])===2);
$p=fixed([[num(2,4)],[num(0,1)]],num(0,3));
$p['stock']=[];
HandsOff::draw($p,0);
check('with nothing to draw the turn passes',$p['turn']===1 && count($p['hands'][0])===1);
$p=fixed([[num(2,4)],[num(2,1)],[num(1,4)]],num(0,3),1);
HandsOff::skip($p);
check('Skip draws a card for the player and passes',$p['turn']===2 && count($p['hands'][1])===2);
$p['owed']=4;
HandsOff::skip($p);
check('Skip pays a debt for the player',$p['owed']===0 && count($p['hands'][2])===5 && $p['turn']===0);
$p['stock']=[num(0,6)];
$p['pile']=[num(0,3)];
$p['colour']=0;
$p['hands'][0]=[num(2,4)];
HandsOff::draw($p,0);
$before=$p['stock'];
HandsOff::skip($p);
check('Skip after a player drew a card that fits keeps it and passes, with no second draw',$p['turn']===1 && $p['drew']===-1 && $p['hands'][0]===[num(0,6),num(2,4)] && $p['stock']===$before && lastEvent($p)['what']==='pass');

// --- last one ---
$three=[[num(0,5),num(0,6)],[num(0,1),num(0,2)],[num(0,4),num(1,4)]];
$p=fixed($three,num(0,3));
HandsOff::play($p,0,num(0,5));
check('playing down to one card leaves the player exposed',$p['exposed']===0 && $p['turn']===1);
HandsOff::play($p,1,num(0,2));
check("the next player's play ends the first exposure; one card left exposes them instead",$p['exposed']===1 && count($p['hands'][0])===1 && count($p['hands'][1])===1);
$p=fixed($three,num(0,3));
HandsOff::play($p,0,num(0,5));
HandsOff::move($p,0,'call');
check('calling it in time makes the player safe',$p['exposed']===-1 && lastEvent($p)['what']==='call');
HandsOff::move($p,1,'catch:0');
check('and a catch afterwards does nothing',count($p['hands'][0])===1);
$p=fixed($three,num(0,3));
HandsOff::play($p,0,num(0,5));
HandsOff::move($p,0,'catch:0');
check('nobody catches themselves',$p['exposed']===0 && count($p['hands'][0])===1);
HandsOff::move($p,2,'catch:0');
check('another player can catch it before the next play: 2 cards',$p['exposed']===-1 && count($p['hands'][0])===3 && lastEvent($p)['what']==='catch' && lastEvent($p)['n']===2);
check("and the turn is still the next player's",$p['turn']===1 && all($p)===range(0,87));
$p=fixed($three,num(0,3));
HandsOff::play($p,0,num(0,5));
HandsOff::play($p,1,num(0,1));
HandsOff::move($p,2,'catch:0');
check('once the next player has played it is too late (they are exposed instead)',$p['exposed']===1 && count($p['hands'][0])===1);

// --- the end ---
$p=fixed([[num(0,5)],[num(0,1),num(0,2)],[num(0,4),num(1,4)]],num(0,3));
HandsOff::play($p,0,num(0,5));
check('playing the last card wins',$p['phase']==='over' && $p['winner']===0 && $p['exposed']===-1);
HandsOff::play($p,1,num(0,1));
HandsOff::draw($p,1);
check('nothing moves once the game is over',$p['phase']==='over' && count($p['hands'][1])===2);
HandsOff::deal($p,3);
check('a new game deals fresh hands',$p['phase']==='play' && array_map('count',$p['hands'])===[7,7,7] && $p['winner']===-1);

// --- moves as sent ---
$p=fixed([[num(0,5),num(0,6)],[num(0,1)]],num(0,3));
$same=$p;
foreach (['','play','play:x','play:'.num(0,5).':9','play:200','dance','draw;rm','catch:','pass'] as $bad) HandsOff::move($p,0,$bad);
check('a move with a bad card, a bad shape or nothing to pass changes nothing',$p===$same);
check('a good one does',HandsOff::move($p,0,'play:'.num(0,5)) && $p['turn']===1);
$names=['Ann','Bo'];
$p=fixed([[brn(),num(2,1),num(2,2)],[num(0,1)]],num(0,3));
HandsOff::play($p,0,brn(),2);
check('a play reads in words, a wild with its colour and what it burned',HandsOff::event($p,lastEvent($p),$names)==='Ann played Bonfire (Pickle), burned 2.');

// --- whole games ---
$broken='';
$ended=0;
$total=0;
for ($n=2;$n<=8;$n++) {
    for ($game=0;$game<14;$game++) {
        $total++;
        $p=started($n);
        for ($steps=0;$p['phase']==='play' && $steps<6000 && $broken==='';$steps++) {
            $seat=$p['turn'];
            $playable=HandsOff::playable($p,$seat);
            $before=count($p['hands'][$seat]);
            if ($p['exposed']>=0 && random_int(0,1)) {
                if (random_int(0,1)) HandsOff::call($p,$p['exposed']);
                else HandsOff::catch($p,($p['exposed']+1+random_int(0,$n-2))%$n,$p['exposed']);
            } elseif ($playable && random_int(0,9)<8) {
                HandsOff::play($p,$seat,$playable[array_rand($playable)],random_int(0,3));
                if ($p['phase']==='play' && $before-lastEvent($p)['n']-1!==count($p['hands'][$seat])) $broken='a play took the wrong number of cards from the hand';
            } elseif ($p['drew']>=0) HandsOff::pass($p,$seat);
            else HandsOff::draw($p,$seat);
            if (all($p)!==range(0,87)) $broken='cards were lost or doubled';
            if ($p['owed']<0 || ($p['owed']>0 && $p['drew']>=0) || !$p['pile']) $broken='a bad debt or an empty pile';
        }
        if ($p['phase']==='over') {
            $ended++;
            if ($p['hands'][$p['winner']]) $broken='the winner still holds cards';
        }
    }
}
check("a hundred random games of 2 to 8 players all end ($ended of $total)",$ended===$total && $broken==='');
check("no card is lost or doubled in any of them ($broken)",$broken==='');

// --- the AI ---
foreach ([0,1,2] as $skill) {
    $done=0;
    for ($game=0;$game<10;$game++) {
        $p=started(4);
        for ($steps=0;$p['phase']==='play' && $steps<4000;$steps++) {
            if (!HandsOff::move($p,$p['turn'],Computer::handsoff($p,$skill))) break;
        }
        if ($p['phase']==='over' && all($p)===range(0,87)) $done++;
    }
    check(['Easy','Medium','Hard'][$skill].' AI only makes moves that fit, and its games end',$done===10);
}
$p=fixed([[num(1,2),gr4(),num(1,4)],[num(0,1)]],num(0,3));
check('when only a wild fits, the AI plays it and names the suit it holds most',Computer::handsoff($p,1)==='play:'.gr4().':1');
$p=fixed([[num(0,2),grb(0),num(1,4)],[num(0,1)]],num(0,3));
$p['owed']=2;
check('under a debt the AI answers with a Grab',Computer::handsoff($p,2)==='play:'.grb(0));
$p=fixed([[num(1,2),num(1,4)],[num(0,1)]],num(0,3));
check('with nothing that fits the AI draws',Computer::handsoff($p,1)==='draw');
$p['drew']=num(2,2);
check('and keeps a drawn card it cannot play',Computer::handsoff($p,1)==='pass');
$p=fixed([[num(0,2),blk(0),num(1,4)],[num(0,1),num(0,4)]],num(0,3));
check('Hard blocks a next player down to two cards',Computer::handsoff($p,2)==='play:'.blk(0));

echo $failed ? "$failed failed\n" : "HandsOff rules: passed\n";
exit($failed ? 1 : 0);
