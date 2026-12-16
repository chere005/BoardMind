<?php
require __DIR__.'/../server/chess.php';
require __DIR__.'/../server/mancala.php';
require __DIR__.'/../server/backgammon.php';
require __DIR__.'/../server/computer.php';

$g=new Chess;
foreach (['f2f3','e7e5','g2g4'] as $key) $g=$g->after($g->legal()[$key]);
if (Computer::chess($g)!=='d8h4') throw new Exception('missed checkmate');
foreach ([Mancala::class,Backgammon::class] as $game) {
    $p=$game::start();
    $result='';
    for ($n=0;$n<3000 && $result==='';$n++) {
        if ($game===Backgammon::class && !$p['dice']) {
            $game::roll($p);
            if (!$p['dice']) continue;
        }
        $key=$game===Mancala::class?Computer::mancala($p)[1]:Computer::backgammon($p);
        $result=$game::play($p,$key);
    }
    if ($result==='') throw new Exception('unfinished game');
    echo "ok AI $game: $result\n";
}

foreach ([0,1,2] as $skill) {
    $g=new Chess;
    if (!isset($g->legal()[Computer::chess($g,$skill)])) throw new Exception('invalid chess skill move');
    $p=Mancala::start();
    if (!isset(Mancala::legal($p)[Computer::mancala($p,[1,3,5][$skill])[1]])) throw new Exception('invalid mancala skill move');
    $p=Backgammon::start();
    while (!$p['dice']) Backgammon::roll($p);
    if (!isset(Backgammon::legal($p)[Computer::backgammon($p,$skill)])) throw new Exception('invalid backgammon skill move');
}
