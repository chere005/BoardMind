<?php
declare(strict_types=1);

final class Backgammon {
    const BAR=24, OFF=25;

    static function start(): array {
        $board=array_fill(0,24,0);
        foreach ([23=>2,12=>5,7=>3,5=>5] as $i=>$count) {
            $board[$i]=$count;
            $board[23-$i]=-$count;
        }
        do {
            $a=random_int(1,6);
            $b=random_int(1,6);
        } while ($a===$b);
        return ['board'=>$board,'bar'=>[0,0],'off'=>[0,0],'turn'=>$a>$b?0:1,
            'dice'=>[$a,$b],'last'=>[],'note'=>"Opening roll  ·  $a vs $b"];
    }

    static function roll(array &$p): void {
        if ($p['dice']) throw new InvalidArgumentException();
        $a=random_int(1,6);
        $b=random_int(1,6);
        $p['dice']=$a===$b?array_fill(0,4,$a):[$a,$b];
        $p['note']='';
        if (!self::legal($p)) {
            $p['dice']=[];
            $p['turn']=1-$p['turn'];
            $p['note']="Blocked  ·  $a + $b passed";
        }
    }

    // White descends, Black ascends.
    private static function steps(array $p): Generator {
        $side=$p['turn'];
        $sign=$side===0?1:-1;
        $points=[];
        $farthest=0;
        if ($p['bar'][$side]) {
            $points[self::BAR]=25;
        } else {
            foreach ($p['board'] as $i=>$count) {
                if ($sign*$count<=0) continue;
                $points[$i]=$side===0?$i+1:24-$i;
                $farthest=max($farthest,$points[$i]);
            }
        }
        foreach (array_unique($p['dice']) as $die) {
            foreach ($points as $from=>$distance) {
                $left=$distance-$die;
                if ($left<=0) {
                    if ($farthest>6 || ($left<0 && $distance<$farthest)) continue;
                    $to=self::OFF;
                } else {
                    $to=$side===0?$left-1:24-$left;
                    if ($sign*$p['board'][$to]<-1) continue;
                }
                yield [$from,$to,$die];
            }
        }
    }

    private static function step(array $p,array $move): array {
        [$from,$to,$die]=$move;
        $side=$p['turn'];
        $sign=$side===0?1:-1;
        if ($from===self::BAR) $p['bar'][$side]--;
        else $p['board'][$from]-=$sign;
        if ($to===self::OFF) {
            $p['off'][$side]++;
        } else {
            if ($p['board'][$to]===-$sign) {
                $p['bar'][1-$side]++;
                $p['board'][$to]=0;
            }
            $p['board'][$to]+=$sign;
        }
        array_splice($p['dice'],array_search($die,$p['dice'],true),1);
        $p['last']=[$from,$to];
        return $p;
    }

    private static function depth(array $p): int {
        $best=0;
        foreach (self::steps($p) as $step) {
            $best=max($best,1+self::depth(self::step($p,$step)));
            if ($best===count($p['dice'])) break;
        }
        return $best;
    }

    static function legal(array $p): array {
        $depth=self::depth($p);
        $moves=[];
        $highest=0;
        foreach (self::steps($p) as $step) {
            if (1+self::depth(self::step($p,$step))!==$depth) continue;
            [$from,$to,$die]=$step;
            if ($depth===1) {
                if ($die<$highest) continue;
                if ($die>$highest) $moves=[];
                $highest=$die;
            }
            // Prefer an exact bear-off when both dice work.
            $key="$from-$to";
            if (!isset($moves[$key]) || $moves[$key][2]>$die) $moves[$key]=$step;
        }
        return $moves;
    }

    static function play(array &$p,string $key): string {
        $move=self::legal($p)[$key]??null;
        if (!$move) throw new InvalidArgumentException();
        $side=$p['turn'];
        $p=self::step($p,$move);
        $p['note']='';
        if ($p['off'][$side]===15) {
            $win=$side===0?'White wins':'Black wins';
            if ($p['off'][1-$side]) return $win;
            $home=array_slice($p['board'],$side===0?0:18,6);
            $back=$p['bar'][1-$side] || array_sum($home)!==0;
            return $win.($back?' by backgammon':' by gammon');
        }
        if (!self::legal($p)) {
            if ($p['dice']) $p['note']='Remaining dice blocked';
            $p['turn']=1-$side;
            $p['dice']=[];
        }
        return '';
    }
}
