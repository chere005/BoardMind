<?php
require __DIR__.'/../server/chess.php';

function expect($value, string $label): void {
    if (!$value) throw new Exception($label);
    echo "ok $label\n";
}
function setup(string $fen): Chess {
    $g=new Chess;
    [$board,$turn,$rights,$ep]=explode(' ',$fen);
    $g->board=preg_replace_callback('/[1-8]/',fn($m)=>str_repeat('.',(int)$m[0]),str_replace('/','',$board));
    $g->white=$turn==='w';
    $g->rights=$rights==='-'?'':$rights;
    if ($ep!=='-') $g->ep=(8-(int)$ep[1])*8+strpos('abcdefgh',$ep[0]);
    return $g;
}
function perft(Chess $g,int $depth): int {
    $moves=$g->legal();
    if ($depth===1) return count($moves);
    $n=0;
    foreach ($moves as $m) $n+=perft($g->after($m),$depth-1);
    return $n;
}
$g=new Chess;
expect(perft($g,4)===197281,'initial position depth 4');
$g=setup('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -');
expect(perft($g,3)===97862,'castling and pins depth 3');
$g=setup('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -');
expect(perft($g,4)===43238,'endgame depth 4');
$g=setup('7k/P7/8/8/8/8/8/4K3 w - -');
foreach (['q','r','b','n'] as $p) expect(isset($g->legal()['a7a8'.$p]),'promotion '.$p);
$g=setup('k3r3/8/8/3pP3/8/8/8/4K3 w - d6');
expect(!isset($g->legal()['e5d6']),'pinned en passant');
$g=setup('7k/5K2/6Q1/8/8/8/8/8 b - -');
expect(!$g->legal() && !$g->check(),'stalemate');
expect(setup('7k/8/8/8/8/8/8/2B1K3 w - -')->dead(),'bare bishop');
