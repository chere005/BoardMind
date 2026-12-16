<?php
require __DIR__.'/../server/mancala.php';
require __DIR__.'/../server/backgammon.php';

function check(bool $ok,string $label): void {
    if (!$ok) throw new Exception($label);
    echo "ok $label\n";
}

$m=Mancala::start();
Mancala::play($m,'pit2');
check($m['turn']===0 && $m['board'][6]===1,'extra turn');
$m['board']=[1,0,0,1,0,0,0,1,0,0,0,4,0,0];
Mancala::play($m,'pit0');
check($m['board'][6]===5 && $m['board'][11]===0,'capture opposite');
$m=Mancala::start();
$m['board']=[0,0,0,0,0,1,19,4,4,4,4,4,4,4];
check(Mancala::play($m,'pit5')!=='' && $m['board'][13]===28,'sweep');
$m=Mancala::start();
$m['board'][5]=14;
Mancala::play($m,'pit5');
check($m['board'][13]===0 && $m['board'][6]===2,'skip opposing store');

$b=Backgammon::start();
$b['turn']=0;
$b['dice']=[1,2];
$b['bar']=[1,0];
$b['board']=array_fill(0,24,0);
$b['board'][23]=-2;
$b['board'][22]=-1;
$b['board'][5]=14;
check(array_keys(Backgammon::legal($b))===['24-22'],'enter before moving');
Backgammon::play($b,'24-22');
check($b['bar']===[0,1] && $b['board'][22]===1,'hit');
$b['board']=array_fill(0,24,0);
$b['turn']=0;
$b['board'][0]=1;
$b['off'][0]=14;
$b['dice']=[2,5];
check(Backgammon::legal($b)['0-25'][2]===5,'larger die when only one is usable');
check(Backgammon::play($b,'0-25')==='White wins by backgammon','backgammon');
$b=Backgammon::start();
$b['turn']=0;
$b['board']=array_fill(0,24,0);
$b['board'][6]=1;
$b['board'][0]=14;
$b['dice']=[6,1];
check(!isset(Backgammon::legal($b)['0-25']),'no early bear-off');
$b['board']=array_fill(0,24,0);
$b['board'][5]=1;
$b['board'][4]=-2;
$b['dice']=[5,6];
check(array_keys(Backgammon::legal($b))===['5-0'],'must use both dice');
$b['board']=array_fill(0,24,0);
$b['board'][10]=15;
$b['dice']=[2,2,2,2];
foreach (['10-8','8-6','6-4','4-2'] as $key) Backgammon::play($b,$key);
check(!$b['dice'] && $b['turn']===1,'doubles grant four moves');

foreach ([Backgammon::class,Mancala::class] as $game) {
    $p=$game::start();
    $result='';
    for ($i=0; $i<4000 && !$result; $i++) {
        if ($game===Backgammon::class && !$p['dice']) {
            $game::roll($p);
            if (!$p['dice']) continue;
        }
        $moves=$game::legal($p);
        $result=$game::play($p,array_key_first($moves));
        if ($game===Mancala::class) {
            if (array_sum($p['board'])!==48) throw new Exception('stones');
        } else {
            foreach ([0,1] as $k) {
                $total=$p['off'][$k]+$p['bar'][$k];
                foreach ($p['board'] as $v) $total+=max(0,$k===0?$v:-$v);
                if ($total!==15) throw new Exception('checkers');
            }
        }
    }
    check($result!=='',"$game complete");
}
