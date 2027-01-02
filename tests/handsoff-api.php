<?php
// HandsOff tables through the website (server/api.php) on a disposable loopback server: seats and names,
// what each seat may see, stale and out-of-turn presses, skipping a player who has gone quiet, the deck
// switch, leaving the waiting room, old clients, and a whole Vs AI game.
// Run by tools/test.sh: php tests/handsoff-api.php http://127.0.0.1:<port>/   (the server started with
// BOARDMIND_SKIP=2 and BOARDMIND_GRACE=0.2, so the waits are short, and BOARDMIND_THEME=0, the picnic)
declare(strict_types=1);

$site=$argv[1]??'';
if (!preg_match('#^http://127\.0\.0\.1:[0-9]+/$#',$site)) { fwrite(STDERR,"loopback URL needed\n"); exit(2); }
$failed=0;
function check(string $label, bool $ok): void {
    global $failed;
    echo ($ok?'ok    ':'FAIL  ').$label."\n";
    if (!$ok) $failed++;
}
function token(int $n): string { return str_pad(dechex($n),48,'a',STR_PAD_LEFT); }

// One request as a client sends it; returns the answer.
function ask(int $who, string $action, array $more=[]): array {
    global $site;
    $data=['action'=>$action,'game'=>'handsoff','client'=>2,'token'=>token($who)]+$more;
    $context=stream_context_create(['http'=>['method'=>'POST','header'=>"Content-Type: application/json\r\n",'content'=>json_encode($data),'ignore_errors'=>true]]);
    return json_decode((string)file_get_contents($site.'api.php',false,$context),true) ?? ['error'=>'not JSON'];
}
function at(int $who, string $room, int $version=0): array { return ask($who,'poll',['room'=>$room,'version'=>$version]); }
function move(int $who, array $v, string $move): array { return ask($who,'move',['room'=>$v['room'],'version'=>$v['version'],'move'=>$move]); }

// --- two players who sent each other their tables ---
foreach ([['chess','mancala'],['handsoff','handsoff'],['backgammon','handsoff']] as [$one,$two]) {
    $a=ask(31,'create',['game'=>$one])['room'];
    $b=ask(32,'create',['game'=>$two])['room'];
    $first=ask(31,'join',['room'=>$b,'from'=>$a]);
    $second=ask(32,'join',['room'=>$a,'from'=>$b]);
    check("$one and $two: the first to join decides, the other stays at that table",$first['room']===$b && $second['room']===$b && $second['ready'] && $first['seat']===1 && $second['seat']===0);
    check("$one and $two: a third person still finds the other table",(ask(33,'join',['room'=>$a])['room']??'')===$a);
}
$a=ask(34,'create',['game'=>'chess'])['room'];
$b=ask(35,'create',['game'=>'chess'])['room'];
check('a table that someone else sits at cannot be left for them',(ask(36,'join',['room'=>$b,'from'=>$a])['room']??'')===$b && (ask(35,'join',['room'=>$a,'from'=>$b])['room']??'')===$a);
$c=ask(37,'create',['game'=>'chess'])['room'];
check('joining a table that is gone leaves no trace',isset(ask(37,'join',['room'=>'100001','from'=>$c])['error']) && (ask(38,'join',['room'=>$c])['room']??'')===$c);
foreach ([7,'x','1234567',$c] as $odd) check('an odd table to come from is ignored: '.json_encode($odd),!isset(ask(37,'join',['room'=>$c,'from'=>$odd])['error']));

// --- a table among friends ---
$v=ask(1,'create',['name'=>'  Ann ','deck'=>'tame']);
$room=$v['room']??'';
check('a HandsOff table opens in its waiting room with the creator named',($v['game']??'')==='handsoff' && $v['phase']==='lobby' && $v['seat']===0 && $v['players'][0]['name']==='Ann' && !$v['ready'] && !$v['canStart']);
check('the waiting room lists the one deck, tame',$v['decks']===['tame'] && $v['tone']==='tame');
check('the view carries the theme and its title',($v['theme']??null)===0 && $v['title']==='Get rid of your snacks before the picnic ends');
$old=json_decode((string)file_get_contents($site.'api.php',false,stream_context_create(['http'=>['method'=>'POST','header'=>"Content-Type: application/json\r\n",
    'content'=>json_encode(['action'=>'join','game'=>'chess','token'=>token(9),'room'=>$room]),'ignore_errors'=>true]])),true);
check('an older BoardMind is asked to update rather than shown a table it cannot draw',($old['error']??'')==='Update BoardMind to join.');
$b=ask(2,'join',['room'=>$room,'name'=>'ann']);
check('a second player joins, and a name already taken gets a number',$b['seat']===1 && $b['players'][1]['name']==='ann 2' && $b['ready'] && $b['canStart']);
$c=ask(3,'join',['room'=>$room,'name'=>"Cy\u{0007}\nrus the Magnificent"]);
check('a name is one printable line of at most 14 characters',$c['players'][2]['name']==='Cy rus the Mag');
$c=ask(3,'name',['room'=>$room,'name'=>'Cy']);
check('a player can rename',$c['players'][2]['name']==='Cy');
$e=ask(4,'join',['room'=>$room,'name'=>'']);
check('an empty name is the seat number',$e['players'][3]['name']==='Player 4');
$e=ask(4,'leave',['room'=>$room]);
$a=at(1,$room);
check('a player can leave the waiting room, and is told so',count($a['players'])===3 && ($e['error']??'')==='You left this table.');
$a=ask(1,'deck',['room'=>$room,'version'=>$a['version'],'deck'=>'sick']);
check('a deck that does not ship leaves the table on tame',$a['tone']==='tame' && $a['suits'][0]==='Jam');
$a=ask(2,'start',['room'=>$room,'version'=>$a['version']]);
check('any player starts the game: seven cards each',$a['phase']==='play' && array_column($a['players'],'cards')===[7,7,7] && count($a['hand'])===7);
check('the joiner after the start is refused',(ask(5,'join',['room'=>$room])['error']??'')==='The game has started. Join between games.');
$views=[at(1,$room),at(2,$room),at(3,$room)];
$private=true;
foreach ($views as $s=>$w) {
    $text=json_encode($w);
    $private=$private && !isset($w['hands']) && !isset($w['pile']) && !isset($w['position']) && !str_contains($text,'"ids"') && is_int($w['stock']);
    foreach ($views as $t=>$x) if ($t!==$s) foreach ($x['hand'] as $card) $private=$private && !in_array($card['id'],array_column($w['hand'],'id'),true);
}
check('each seat sees its own hand and the others only as counts; the stock and pile never',$private);
$turn=$views[0]['turn'];
$mover=$turn+1;
$w=$views[$turn];
$other=$views[($turn+1)%3];
check('only the player to move may draw, and only their cards are lit',$w['canDraw'] && $w['drawLabel']==='Draw' && !$other['canDraw'] && !array_filter(array_column($other['hand'],'ok')));
check("the others wait before they may skip the player to move",$other['skipIn']>0 && $w['skipIn']===-1);
check('a play from the wrong seat is refused',(move(($turn+1)%3+1,$other,'draw')['error']??'')==='That move is unavailable.');
$stale=$w;
$w=move($mover,$w,'draw');
$after=at($mover,$room);
$x=ask($mover,'move',['room'=>$room,'version'=>$stale['version'],'move'=>'draw']);
check('a press on an older view changes nothing',at($mover,$room)['version']===$after['version']);
check('the draw is told to everyone',str_contains(end($after['log']),'drew a card'));
$watch=at(($after['turn']+1)%3+1,$room);
check('skipping a player who has not gone quiet is refused',(ask(($after['turn']+1)%3+1,'skip',['room'=>$room,'version'=>$watch['version']])['error']??'')==='That move is unavailable.');
sleep(2);
$watch=at(($after['turn']+1)%3+1,$room);
$skipped=ask(($after['turn']+1)%3+1,'skip',['room'=>$room,'version'=>$watch['version']]);
check('after a quiet spell another player skips them, and the turn moves on'.(isset($skipped['error'])?' ('.$skipped['error'].')':''),($skipped['error']??'')==='' && $skipped['turn']!==$after['turn'] && preg_match('/passed over|kept the card/',end($skipped['log'])));
for ($i=4;$i<=9;$i++) ask($i,'join',['room'=>$room]);
check('a stranger cannot read the table',(at(9,$room)['error']??'')!=='');

// --- full tables ---
$f=ask(11,'create',['name'=>'Host']);
for ($i=12;$i<=18;$i++) ask($i,'join',['room'=>$f['room']]);
check('eight fit and a ninth is refused as a full room',count(at(11,$f['room'])['players'])===8 && (ask(19,'join',['room'=>$f['room']])['error']??'')==='This room is already full.');

// --- Vs AI ---
$v=ask(21,'create',['solo'=>true,'skill'=>1,'name'=>'Sol']);
check('Vs AI deals at once to you and three computer players',$v['solo'] && $v['phase']==='play' && count($v['players'])===4 && array_column($v['players'],'ai')===[false,true,true,true] && $v['skipIn']===-1);
$moves=0;
for ($i=0;$i<3000 && $v['phase']==='play';$i++) {
    if ($v['turn']!==$v['seat']) {
        $next=at(21,$v['room'],$v['version']);
        if (!($next['same']??false)) $v=$next;
        else usleep(60000);
        continue;
    }
    $ok=array_values(array_filter($v['hand'],fn(array $c): bool => $c['ok']));
    $move=$ok ? 'play:'.$ok[0]['id'].($ok[0]['s']<0?':0':'') : ($v['canPass'] ? 'pass' : 'draw');
    $v=move(21,$v,$move);
    if ($v['canCall']??false) $v=ask(21,'move',['room'=>$v['room'],'version'=>$v['version'],'move'=>'call']);
    $moves++;
}
check("a whole Vs AI game plays out to a winner ($moves moves of yours)",$v['phase']==='over' && str_ends_with($v['result'],' wins'));
$v=ask(21,'again',['room'=>$v['room'],'version'=>$v['version']]);
check('New game deals again',$v['phase']==='play' && array_column($v['players'],'cards')===[7,7,7,7]);

echo $failed ? "$failed failed\n" : "HandsOff tables: passed\n";
exit($failed ? 1 : 0);
