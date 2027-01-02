<?php
declare(strict_types=1);
require_once __DIR__.'/chess.php';
require_once __DIR__.'/mancala.php';
require_once __DIR__.'/backgammon.php';
require_once __DIR__.'/computer.php';
require_once __DIR__.'/handsoff.php';
const GAMES=['mancala'=>Mancala::class,'backgammon'=>Backgammon::class];
header('Content-Type: application/json');
header('Cache-Control: no-store');

function reply(array $data): never {
    echo json_encode($data, JSON_THROW_ON_ERROR);
    exit;
}
function fail(string $message): never { reply(['error'=>$message]); }

function resetGame(array &$r): void {
    $game=GAMES[$r['game']??'chess']??null;
    if ($game) {
        $r['position']=$game::start();
        $r['result']='';
        $r['again']=$r['offer']=-1;
        return;
    }
    $g=new Chess;
    $legal=$g->legal();
    $r['position']=(array)$g;
    $r['history']=[];
    $r['last']=[];
    $r['counts']=[$g->key($legal)=>1];
    $r['result']='';
    $r['offer']=-1;
    $r['again']=-1;
    $r['claim']='';
}

function play(array &$r, Chess $g, string $uci): void {
    $legal=$g->legal();
    if (!isset($legal[$uci])) fail('That move is no longer available.');
    $move=$legal[$uci];
    $san=$g->notation($move,$legal);
    $g=$g->after($move);
    $next=$g->legal();
    $check=$g->check();
    $key=$g->key($next);
    if ($g->quiet===0) $r['counts']=[];
    $count=($r['counts'][$key]??0)+1;
    $r['counts'][$key]=$count;
    $r['position']=(array)$g;
    $r['last']=array_slice($move,0,2);
    $r['history'][]=$san.($check ? ($next?'+':'#') : '');
    $r['offer']=-1;
    $r['claim']=$count>=3?'repetition':($g->quiet>=100?'50 moves':'');
    if (!$next) $r['result']=$check ? ($g->white?'Black':'White').' wins by checkmate' : 'Draw by stalemate';
    elseif ($g->dead()) $r['result']='Draw by insufficient material';
    elseif ($count>=5) $r['result']='Draw by repetition';
    elseif ($g->quiet>=150) $r['result']='Draw by 75 moves';
}

function change(array &$r, string $action, string $id, array $in): void {
    if (($r['game']??'')==='handsoff') {
        handsoffChange($r,$action,$id,$in);
        return;
    }
    if ($action==='join' && count($r['ids'])===1 && $r['ids'][0]!==$id) {
        $r['ids'][]=$id;
        $r['version']++;
        return;
    }
    $seat=array_search($id,$r['ids'],true);
    if ($seat===false) fail('This room is already full.');
    if ($action==='poll' && ($r['solo']??false) && $r['result']==='' && ($in['version']??null)===$r['version']) {
        computerTurn($r);
        return;
    }
    if (in_array($action,['create','join','poll'],true)) return;
    if (($in['version']??null)!==$r['version']) return;
    if (count($r['ids'])!==2) fail('Waiting for your opponent.');
    $game=GAMES[$r['game']??'chess']??null;
    $turn=$game ? $r['position']['turn'] : ($r['position']['white']?0:1);
    if ($r['result']!=='') {
        if ($action!=='again') return;
        if (($r['solo']??false) || $r['again']===1-$seat) {
            $r['ids']=array_reverse($r['ids']);
            resetGame($r);
        } else $r['again']=$seat;
    } elseif ($action==='resign') {
        $r['result']=($seat===0?'Black':'White').' wins by resignation';
    } elseif ($action==='draw') {
        if ($r['offer']===1-$seat) $r['result']='Draw by agreement';
        elseif (!$game && $seat===$turn && $r['claim']!=='') $r['result']='Draw by '.$r['claim'];
        elseif ($r['solo']??false) return;
        else $r['offer']=$r['offer']===$seat?-1:$seat;
    } elseif ($action==='roll' && $seat===$turn && $game===Backgammon::class) {
        Backgammon::roll($r['position']);
        $r['offer']=-1;
    } elseif ($action==='move' && $seat===$turn && is_string($in['move']??null)) {
        if ($game) {
            $r['result']=$game::play($r['position'],$in['move']);
            $r['offer']=-1;
        } else play($r,position($r),$in['move']);
    } else fail('It is not your turn.');
    $r['version']++;
}

function computerTurn(array &$r): void {
    $p=$r['position'];
    $turn=$p['turn']??($p['white']?0:1);
    if ($r['ids'][$turn]!==Computer::ID) return;
    $action='move';
    $key='';
    $skill=$r['skill']??1;
    if ($r['game']==='chess') {
        if ($r['claim']!=='') $action='draw';
        else $key=Computer::chess(position($r),$skill);
    } elseif ($r['game']==='mancala') {
        [, $key]=Computer::mancala($p,[1,3,5][$skill]);
    } elseif (!$p['dice']) $action='roll';
    else $key=Computer::backgammon($p,$skill);
    change($r,$action,Computer::ID,['version'=>$r['version'],'move'=>$key]);
}

// --- HandsOff: 2 to 8 seats, each with a name; the rules are in handsoff.php ---

const HANDSOFF_AI=3;  // computer seats at a Vs AI table
const NAME_MAX=14;
function skipAfter(): int { return max(1,(int)(getenv('BOARDMIND_SKIP') ?: 60)); }  // seconds before others may skip a player
function graceAfter(): float { return (float)(getenv('BOARDMIND_GRACE') ?: 2.5); }  // seconds the AI waits on a last card

function isComputer(string $id): bool { return str_starts_with($id,Computer::ID); }

// A seat's name: printable, one line, at most NAME_MAX characters, "Player N" when empty, and never one
// another seat at the table already has.
function seatName(mixed $name, array $names, int $seat): string {
    $name=is_string($name) ? preg_replace('/[\p{C}\s]+/u',' ',$name) : '';
    $name=trim(preg_replace('/^(.{0,'.NAME_MAX.'}).*$/us','$1',trim($name??''))??'');
    if ($name==='') $name='Player '.($seat+1);
    $base=$name;
    $taken=array_map('mb_strtolower_safe',array_diff_key($names,[$seat=>true]));
    for ($k=2; in_array(mb_strtolower_safe($name),$taken,true); $k++) {
        $name=preg_replace('/^(.{0,'.(NAME_MAX-1-strlen((string)$k)).'}).*$/us','$1',$base).' '.$k;
    }
    return $name;
}
function mb_strtolower_safe(string $s): string { return function_exists('mb_strtolower') ? mb_strtolower($s) : strtolower($s); }

function handsoffCreate(array &$r, array $in): void {
    $r['names']=[seatName($in['name']??'',[],0)];
    $r['position']=HandsOff::lobby(Decks::known($in['deck']??''));
    HandsOff::seat($r['position']);
    if ($r['solo']) {
        for ($k=1;$k<=HANDSOFF_AI;$k++) {
            $r['ids'][]=Computer::ID.":$k";
            $r['names'][]=seatName("AI $k",$r['names'],$k);
            HandsOff::seat($r['position']);
        }
        HandsOff::deal($r['position'],count($r['ids']));
    }
    $r['result']='';
    $r['at']=microtime(true);
}

function handsoffChange(array &$r, string $action, string $id, array $in): void {
    $p=&$r['position'];
    $seat=array_search($id,$r['ids'],true);
    if ($seat===false) {
        if ($action!=='join') fail('This room is already full.');
        if ($p['phase']==='play') fail('The game has started. Join between games.');
        if (!HandsOff::seat($p)) fail('This room is already full.');
        $r['names'][]=seatName($in['name']??'',$r['names'],count($r['ids']));
        $r['ids'][]=$id;
        handsoffChanged($r);
        return;
    }
    if ($action==='poll' && ($r['solo']??false) && ($in['version']??null)===$r['version']) {
        if (handsoffComputer($r)) handsoffChanged($r);
        return;
    }
    if (in_array($action,['create','join','poll'],true)) return;
    $ok=false;
    if ($action==='name') {
        $r['names'][$seat]=seatName($in['name']??'',$r['names'],$seat);
        $ok=true;
    } elseif ($action==='leave') {
        if (count($r['ids'])>1 && HandsOff::unseat($p,$seat)) {
            array_splice($r['ids'],$seat,1);
            array_splice($r['names'],$seat,1);
            $ok=true;
        }
    } elseif (($in['version']??null)!==$r['version']) {
        return;  // pressed on an older view: it no longer applies
    } elseif ($action==='deck') {
        if ($p['phase']!=='play') {
            $tone=Decks::known($in['deck']??'');
            if ($tone!==$p['tone']) $p['theme']=Decks::pick($tone);
            $p['tone']=$tone;
            $ok=true;
        }
    } elseif ($action==='start' || $action==='again') {
        $ok=HandsOff::deal($p,count($r['ids']));
    } elseif ($action==='skip') {
        $ok=!($r['solo']??false) && $p['phase']==='play' && $seat!==$p['turn'] && microtime(true)-$r['at']>=skipAfter() && HandsOff::skip($p);
    } elseif ($action==='move' && is_string($in['move']??null)) {
        $ok=HandsOff::move($p,$seat,$in['move']);
    }
    if (!$ok) fail('That move is unavailable.');
    handsoffChanged($r);
}

function handsoffChanged(array &$r): void {
    $p=$r['position'];
    $r['result']=$p['phase']==='over' ? ($r['names'][$p['winner']]??'A player').' wins' : '';
    $r['at']=microtime(true);
    $r['version']++;
}

// One step of a Vs AI table, asked by the player's poll: a computer seat catches a player who did not call
// their last card (after a grace to call it), or makes its move and calls its own last card. Returns
// whether anything changed. The AI waits while a last card may still be called or caught.
function handsoffComputer(array &$r): bool {
    $p=&$r['position'];
    if ($p['phase']!=='play' || !isComputer($r['ids'][$p['turn']])) return false;
    $skill=$r['skill']??1;
    $x=$p['exposed'];
    if ($x>=0) {
        if (microtime(true)-$r['at']<graceAfter()) return false;
        if (!isComputer($r['ids'][$x]) && $skill>0) return HandsOff::catch($p,$p['turn'],$x);
    }
    $seat=$p['turn'];
    if (!HandsOff::move($p,$seat,Computer::handsoff($p,$skill))) return false;
    if ($p['exposed']===$seat && ($skill>0 || random_int(0,1)===1)) HandsOff::call($p,$seat);
    return true;
}

// Everything one seat may see: its own hand, everyone's card count, the top card, and what was played.
function handsoffView(array $r, string $id, string $code): array {
    $p=$r['position'];
    $seat=array_search($id,$r['ids'],true);
    if ($seat===false) fail('You left this table.');
    $n=count($r['ids']);
    $playing=$p['phase']!=='lobby';
    $live=$p['phase']==='play';
    $theme=Decks::theme($p);
    $deck=Decks::deck($p['tone'],$theme);
    $players=[];
    foreach ($r['ids'] as $s=>$who) {
        $players[]=['name'=>$r['names'][$s],'cards'=>$playing ? count($p['hands'][$s]??[]) : 0,'turn'=>$live && $s===$p['turn'],
            'last'=>$live && $s===$p['exposed'],'ai'=>isComputer($who)];
    }
    $out=['game'=>'handsoff','room'=>$code,'seat'=>$seat,'version'=>$r['version'],'phase'=>$p['phase'],'ready'=>$n>=2,
        'players'=>$players,'turn'=>$p['turn'],'tone'=>$p['tone'],'theme'=>$theme,'decks'=>array_keys(Decks::ALL),'title'=>$deck['title'],
        'suits'=>$deck['suits'],'result'=>$r['result'],'canStart'=>!$live && $n>=HandsOff::MIN_PLAYERS,'hand'=>[],'log'=>[],
        'last'=>[],'max'=>HandsOff::MAX_PLAYERS];
    if (!$playing) return $out;
    $out['hand']=array_map(fn(int $c): array => HandsOff::describe($p['tone'],$c,$theme)+['ok'=>HandsOff::canPlay($p,$seat,$c)],$p['hands'][$seat]??[]);
    $out['top']=HandsOff::describe($p['tone'],end($p['pile']),$theme);
    $out['colour']=$p['colour'];
    $out['owed']=$p['owed'];
    $out['clockwise']=$p['direction']>0;
    $out['stock']=count($p['stock']);
    $out['log']=array_map(fn(array $e): string => HandsOff::event($p,$e,$r['names']),array_slice($p['history'],-8));
    if (!$live) return $out;
    $mine=$seat===$p['turn'];
    $out['canDraw']=$mine && $p['drew']<0;
    $out['drawLabel']=$p['owed']>0 ? 'Take '.$p['owed'] : 'Draw';
    $out['canPass']=$mine && $p['drew']>=0;
    $out['canCall']=$p['exposed']===$seat;
    $out['catch']=$p['exposed']>=0 && $p['exposed']!==$seat ? ['seat'=>$p['exposed'],'name'=>$r['names'][$p['exposed']]] : null;
    $out['skipIn']=!($r['solo']??false) && !$mine ? max(0.0,skipAfter()-(microtime(true)-$r['at'])) : -1;
    return $out;
}

function position(array $r): Chess {
    $g=new Chess;
    foreach ($r['position'] as $key=>$value) $g->$key=$value;
    return $g;
}

function view(array $r, string $id, string $code): array {
    if (($r['game']??'')==='handsoff') return handsoffView($r,$id,$code);
    $game=GAMES[$r['game']??'chess']??null;
    $seat=array_search($id,$r['ids'],true);
    $turn=$game ? $r['position']['turn'] : ($r['position']['white']?0:1);
    $ready=count($r['ids'])===2;
    $canMove=$ready && $turn===$seat && $r['result']==='';
    if ($game) {
        return ['game'=>$r['game'],'room'=>$code,'seat'=>$seat,'ready'=>$ready,
            'legal'=>$canMove?$game::legal($r['position']):[], 'claim'=>'',
            'result'=>$r['result'],'again'=>$r['again'],'offer'=>$r['offer'],
            'version'=>$r['version']] + $r['position'];
    }
    $g=position($r);
    return [
        'game'=>'chess','room'=>$code,'seat'=>$seat,'turn'=>$turn,'ready'=>$ready,'board'=>$g->board,
        'check'=>$g->check(),'legal'=>$canMove?$g->legal():[],
        'history'=>$r['history'],'ply'=>count($r['history']),
    ] + array_intersect_key($r,array_flip(['version','last','result','offer','claim','again']));
}

if ($_SERVER['REQUEST_METHOD']!=='POST' || (int)($_SERVER['CONTENT_LENGTH']??0)>1024) fail('Invalid request.');
$in=json_decode(file_get_contents('php://input',false,null,0,1025),true,4);
$action=$in['action']??null;
$token=$in['token']??null;
if (!is_string($action) || !is_string($token) || !preg_match('/^[a-f0-9]{48}$/D',$token)) fail('Invalid session.');
$id=hash('sha256',$token);
$dir=getenv('BOARDMIND_DATA') ?: '/home/protected/boardmind-data';
$code=$in['room']??'';
$create=$action==='create';
if ($create) {
    $client=hash('sha256',$_SERVER['REMOTE_ADDR']);
    $recent=0;
    $files=glob("$dir/*.json");
    if (random_int(1,20)===1 || count($files)>500) {
        foreach ($files as $file) if (filemtime($file)<time()-172800) @unlink($file);
    }
    foreach ($files as $file) {
        if (!is_file($file) || filemtime($file)<time()-3600) continue;
        $owner=json_decode((string)@file_get_contents($file),true)['owner']??null;
        if ($owner===$client && ++$recent>=30) fail('Table limit reached. Reuse an existing code.');
    }
    if (count(glob("$dir/*.json"))>1000) fail('No tables available. Try later.');
    $code=(string)random_int(100000,999999);
}
if (!is_string($code) || !preg_match('/^[0-9]{6}$/D',$code)) fail('Enter a six-digit code.');
// Two players who send each other their tables both join, each leaving their own. Whoever comes first decides: the table
// they left points to the one they went to for a minute, and the other player, coming from there, stays where they are.
$from=$action==='join' ? ($in['from']??'') : '';
if (!is_string($from) || !preg_match('/^[0-9]{6}$/D',$from) || $from===$code) $from='';
$locks=array_unique(array_filter([substr($code,0,2),substr($from,0,2)]));
sort($locks);  // always in this order, so two requests never wait for each other
foreach ($locks as $k=>$name) {
    $locks[$k]=fopen("$dir/$name.lock",'c');
    if (!$locks[$k] || !flock($locks[$k],LOCK_EX)) fail('Please retry.');
}
if ($from!=='' && is_file("$dir/$from.json")) {
    $left=json_decode((string)file_get_contents("$dir/$from.json"),true)?:[];
    if (!in_array($id,$left['ids']??[],true)) $from='';
    else {
        $went=is_file("$dir/$code.json") ? json_decode((string)file_get_contents("$dir/$code.json"),true)['went']??null : null;
        if (($went['to']??'')===$from && $went['at']>time()-60) {
            $code=$from;
            $from='';
        }
    }
} else $from='';
$path="$dir/$code.json";
if ($create) {
    if (file_exists($path)) fail('Room busy. Try again.');
    $kind=$in['game']??'chess';
    if (!in_array($kind,['chess','mancala','backgammon','handsoff'],true)) fail('Unknown game.');
    $r=['game'=>$kind,'version'=>1,'ids'=>[$id],'owner'=>$client];
    $r['solo']=($in['solo']??false)===true;
    $r['skill']=in_array($in['skill']??null,[0,1,2],true)?$in['skill']:1;
    if ($kind==='handsoff') handsoffCreate($r,$in);
    else {
        if ($r['solo']) $r['ids'][]=Computer::ID;
        resetGame($r);
    }
} else {
    if (!is_file($path) || filemtime($path)<time()-172800) fail('Room not found or expired.');
    $r=json_decode(file_get_contents($path),true,16,JSON_THROW_ON_ERROR);
}
$before=$r['version'];
if (($r['game']??'chess')!=='chess' && !isset($in['game'])) fail('Update BoardMind to join.');
if (($r['game']??'')==='handsoff' && ($in['client']??1)<2) fail('Update BoardMind to join.');
try {
    change($r,$action,$id,$in);
} catch (InvalidArgumentException $e) {
    fail('That move is unavailable.');
}
if ($create || $before!==$r['version']) {
    if (!file_put_contents("$path.new",json_encode($r,JSON_THROW_ON_ERROR)) || !rename("$path.new",$path)) fail('Could not save. Try again.');
}
if ($from!=='') {
    $left['went']=['to'=>$code,'at'=>time()];
    if (file_put_contents("$dir/$from.json.new",json_encode($left,JSON_THROW_ON_ERROR))) rename("$dir/$from.json.new","$dir/$from.json");
}
if ($action==='poll' && ($in['version']??null)===$r['version']) reply(['same'=>true]);
reply(['solo'=>$r['solo']??false] + view($r,$id,$code));
