<?php
declare(strict_types=1);

final class Computer {
    const ID='computer';
    const VALUE=['p'=>100,'n'=>320,'b'=>330,'r'=>500,'q'=>900,'k'=>0];

    private static function score(Chess $g): int {
        $score=0;
        foreach (str_split($g->board) as $i=>$piece) {
            if ($piece==='.') continue;
            $p=strtolower($piece);
            $white=ctype_upper($piece);
            $rank=$white?7-intdiv($i,8):intdiv($i,8);
            $center=7-abs(3.5-$i%8)-abs(3.5-$rank);
            $bonus=match ($p) {
                'p'=>5*$rank+3*$center,
                'n','b'=>6*$center,
                'k'=>($rank===0 && in_array($i%8,[2,6]))?35:-4*$center,
                default=>$center,
            };
            $score+=($white?1:-1)*(self::VALUE[$p]+$bonus);
        }
        return (int)$score;
    }

    static function chess(Chess $g, int $skill=1): string {
        $legal=$g->legal();
        if ($skill===0) return array_rand($legal);
        if ($skill===1) {
            $sign=$g->white?1:-1;
            $best=-PHP_INT_MAX;
            $choice='';
            foreach ($legal as $key=>$move) {
                $next=$g->after($move);
                $score=$sign*self::score($next)+($next->check()?15:0);
                if ($next->check() && !$next->legal()) return $key;
                if ($score>$best) { $best=$score; $choice=$key; }
            }
            return $choice;
        }
        $sign=$g->white?1:-1;
        $best=-PHP_INT_MAX;
        $choices=[];
        foreach ($g->legal() as $key=>$move) {
            $next=$g->after($move);
            $replies=$next->legal();
            $check=$next->check();
            if (!$replies && $check) return $key;
            $score=0;
            if ($replies && !$next->dead()) {
                $score=PHP_INT_MAX;
                foreach ($replies as $reply) {
                    $after=$next->after($reply);
                    $value=$sign*self::score($after)+($check?10:0);
                    if ($after->check()) $value-=$after->legal()?15:100000;
                    $score=min($score,$value);
                    if ($score<$best) break;
                }
            }
            if ($score>$best) {
                $choices=[];
                $best=$score;
            }
            if ($score===$best) $choices[]=$key;
        }
        return $choices[array_rand($choices)];
    }

    static function mancala(array $p, int $depth=5, int $alpha=-9999, int $beta=9999): array {
        $white=$p['turn']===0;
        $best=$white?-9999:9999;
        $choice='';
        foreach (Mancala::legal($p) as $key=>$move) {
            $next=$p;
            $outcome=Mancala::play($next,$key);
            $margin=$next['board'][6]-$next['board'][13];
            if ($outcome!=='') $value=100*$margin;
            elseif ($depth===1) $value=10*$margin+($next['turn']===0?3:-3);
            else [$value]=self::mancala($next,$depth-1,$alpha,$beta);
            if ($white?$value>$best:$value<$best) {
                $best=$value;
                $choice=$key;
            }
            if ($white) $alpha=max($alpha,$best);
            else $beta=min($beta,$best);
            if ($beta<=$alpha) break;
        }
        return [$best,$choice];
    }

    static function backgammon(array $p, int $skill=1): string {
        if ($skill===0) return array_rand(Backgammon::legal($p));
        $side=$p['turn'];
        $best=-PHP_INT_MAX;
        foreach (Backgammon::legal($p) as $key=>[$from,$to,$die]) {
            $sign=$side===0?1:-1;
            $score=$die;
            if ($skill===1) {
                $score+=($to===Backgammon::OFF?20:0);
                if ($score>$best) { $choice=$key; $best=$score; }
                continue;
            }
            if ($from!==Backgammon::BAR && $sign*$p['board'][$from]===2) $score-=6;
            if ($to===Backgammon::OFF) $score+=30;
            else {
                $count=$p['board'][$to]*$sign;
                if ($count===-1) $score+=22;
                if ($count===1) $score+=10;
                if ($count===0) $score-=4;
                if ($count>=4) $score-=3;
            }
            if ($score>$best) {
                $choice=$key;
                $best=$score;
            }
        }
        return $choice;
    }
}
