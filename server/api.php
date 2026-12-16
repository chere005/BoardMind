<?php
declare(strict_types=1);
require_once __DIR__.'/chess.php';
require_once __DIR__.'/mancala.php';
require_once __DIR__.'/backgammon.php';
require_once __DIR__.'/computer.php';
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

function position(array $r): Chess {
    $g=new Chess;
    foreach ($r['position'] as $key=>$value) $g->$key=$value;
    return $g;
}

function view(array $r, string $id, string $code): array {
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
        'history'=>array_slice($r['history'],-10),'ply'=>count($r['history']),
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
$path="$dir/$code.json";
$lock=fopen("$dir/".substr($code,0,2).'.lock','c');
if (!$lock || !flock($lock,LOCK_EX)) fail('Please retry.');
if ($create) {
    if (file_exists($path)) fail('Room busy. Try again.');
    $kind=$in['game']??'chess';
    if (!in_array($kind,['chess','mancala','backgammon'],true)) fail('Unknown game.');
    $r=['game'=>$kind,'version'=>1,'ids'=>[$id],'owner'=>$client];
    $r['solo']=($in['solo']??false)===true;
    $r['skill']=in_array($in['skill']??null,[0,1,2],true)?$in['skill']:1;
    if ($r['solo']) $r['ids'][]=Computer::ID;
    resetGame($r);
} else {
    if (!is_file($path) || filemtime($path)<time()-172800) fail('Room not found or expired.');
    $r=json_decode(file_get_contents($path),true,16,JSON_THROW_ON_ERROR);
}
$before=$r['version'];
if (($r['game']??'chess')!=='chess' && !isset($in['game'])) fail('Update BoardMind to join.');
try {
    change($r,$action,$id,$in);
} catch (InvalidArgumentException $e) {
    fail('That move is unavailable.');
}
if ($create || $before!==$r['version']) {
    if (!file_put_contents("$path.new",json_encode($r,JSON_THROW_ON_ERROR)) || !rename("$path.new",$path)) fail('Could not save. Try again.');
}
if ($action==='poll' && ($in['version']??null)===$r['version']) reply(['same'=>true]);
reply(['solo'=>$r['solo']??false] + view($r,$id,$code));
