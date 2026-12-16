<?php
declare(strict_types=1);

final class Mancala {
    static function start(): array {
        return ['board'=>[4,4,4,4,4,4,0,4,4,4,4,4,4,0], 'turn'=>0, 'last'=>[], 'note'=>''];
    }

    static function legal(array $p): array {
        $moves=[];
        $start=7*$p['turn'];
        for ($i=$start;$i<$start+6;$i++) {
            if ($p['board'][$i]) $moves["pit$i"]=[$i];
        }
        return $moves;
    }

    static function play(array &$p,string $key): string {
        $move=self::legal($p)[$key]??null;
        if (!$move) throw new InvalidArgumentException();
        $board=&$p['board'];
        $home=6+7*$p['turn'];
        $i=$move[0];
        $stones=$board[$i];
        $board[$i]=0;
        while ($stones>0) {
            $i=($i+1)%14;
            if ($i===19-$home) continue;
            $board[$i]++;
            $stones--;
        }
        $p['last']=[$move[0],$i];
        $p['note']='';
        if ($i===$home) {
            $p['note']='Extra turn';
        } else {
            if ($i<$home && $i>=$home-6 && $board[$i]===1 && $board[12-$i]>0) {
                $take=$board[12-$i]+1;
                $board[$home]+=$take;
                $board[$i]=$board[12-$i]=0;
                $p['note']="Captured $take";
            }
            $p['turn']=1-$p['turn'];
        }
        $a=array_sum(array_slice($board,0,6));
        $b=array_sum(array_slice($board,7,6));
        if ($a && $b) return '';
        $board[6]+=$a;
        $board[13]+=$b;
        for ($j=0;$j<6;$j++) $board[$j]=$board[$j+7]=0;
        $result=$board[6]===$board[13]?'Draw':($board[6]>$board[13]?'White wins':'Black wins');
        return $result.'  ·  '.$board[6].'–'.$board[13];
    }
}
