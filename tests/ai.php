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
