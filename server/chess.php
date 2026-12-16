<?php
declare(strict_types=1);

final class Chess {
    const START = 'rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR';
    const STRAIGHT = [[1,0],[-1,0],[0,1],[0,-1]];
    const DIAGONAL = [[1,1],[-1,-1],[1,-1],[-1,1]];
    const KNIGHT = [[1,2],[1,-2],[-1,2],[-1,-2],[2,1],[2,-1],[-2,1],[-2,-1]];
    const ROOK = [0=>'q',7=>'k',56=>'Q',63=>'K'];
    public string $board = self::START;
    public bool $white = true;
    public string $rights = 'KQkq';
    public int $ep = -1;
    public int $quiet = 0;

    static function square(int $i): string {
        return 'abcdefgh'[$i%8] . (8-intdiv($i,8));
    }

    static function step(int $i, int $dx, int $dy): int {
        $x = $i%8 + $dx;
        $y = intdiv($i,8) + $dy;
        return $x<0 || $x>7 || $y<0 || $y>7 ? -1 : 8*$y+$x;
    }

    function check(): bool {
        return $this->attacked(strpos($this->board, $this->white ? 'K' : 'k'));
    }

    function attacked(int $i): bool {
        foreach ([self::STRAIGHT,self::DIAGONAL,self::KNIGHT] as $kind=>$dirs) {
            foreach ($dirs as [$dx,$dy]) {
                $j = $i;
                for ($n=1; ($j=self::step($j,$dx,$dy))>=0; $n++) {
                    $p = $this->board[$j];
                    if ($p==='.' && $kind!==2) continue;
                    if ($p==='.' || ctype_upper($p)===$this->white) break;
                    $p = strtolower($p);
                    if ($kind===2) {
                        if ($p==='n') return true;
                        break;
                    }
                    if ($p==='q' || $p===($kind===0?'r':'b')) return true;
                    if ($n===1 && ($p==='k' || ($kind===1 && $p==='p' && $dy===($this->white?-1:1)))) return true;
                    break;
                }
            }
        }
        return false;
    }

    function targets(int $i, string $p): Generator {
        if ($p==='p') {
            $dir = $this->white ? -8 : 8;
            $j = $i+$dir;
            if ($this->board[$j]==='.') {
                yield $j;
                if (intdiv($i,8)===($this->white?6:1) && $this->board[$j+$dir]==='.') yield $j+$dir;
            }
            foreach ([-1,1] as $dx) {
                $to = self::step($j,$dx,0);
                if ($to>=0 && ($to===$this->ep || $this->board[$to]!=='.')) yield $to;
            }
            return;
        }
        if ($p==='k' && $i===($this->white?60:4) && !$this->check()) {
            foreach ([-1,1] as $d) {
                $rook = $i+($d===1?3:-4);
                if (!str_contains($this->rights,self::ROOK[$rook])) continue;
                if ($this->board[$i+$d]!=='.' || $this->board[$i+2*$d]!=='.') continue;
                if ($d===-1 && $this->board[$i-3]!=='.') continue;
                if (!$this->attacked($i+$d)) yield $i+2*$d;
            }
        }
        $dirs = match($p) {
            'n'=>self::KNIGHT, 'r'=>self::STRAIGHT, 'b'=>self::DIAGONAL,
            default=>array_merge(self::STRAIGHT,self::DIAGONAL),
        };
        foreach ($dirs as [$dx,$dy]) {
            $j = $i;
            while (($j=self::step($j,$dx,$dy))>=0) {
                yield $j;
                if ($this->board[$j]!=='.' || $p==='n' || $p==='k') break;
            }
        }
    }

    function legal(): array {
        $moves = [];
        for ($i=0; $i<64; $i++) {
            $p = $this->board[$i];
            if ($p==='.' || ctype_upper($p)!==$this->white) continue;
            $p = strtolower($p);
            foreach ($this->targets($i,$p) as $j) {
                if ($this->board[$j]!=='.' && ctype_upper($this->board[$j])===$this->white) continue;
                $next = clone $this;
                $next->apply($i,$j);
                if ($next->check()) continue;
                $uci = self::square($i).self::square($j);
                $choices = $p==='p' && ($j<8 || $j>=56) ? ['q','r','b','n'] : [''];
                foreach ($choices as $c) $moves[$uci.$c] = [$i,$j,$c];
            }
        }
        return $moves;
    }

    private function apply(int $i,int $j,string $promotion=''): void {
        $piece = $this->board[$i];
        $p = strtolower($piece);
        $this->quiet = ($p==='p' || $this->board[$j]!=='.') ? 0 : $this->quiet+1;
        if ($p==='p' && $j===$this->ep) $this->board[$j+($this->white?8:-8)]='.';
        $this->ep = $p==='p' && abs($j-$i)===16 ? intdiv($i+$j,2) : -1;
        if ($p==='k') {
            $this->rights = str_replace($this->white?['K','Q']:['k','q'],'',$this->rights);
            if (abs($j-$i)===2) {
                $rook = $j>$i ? $i+3 : $i-4;
                $this->board[intdiv($i+$j,2)]=$this->board[$rook];
                $this->board[$rook]='.';
            }
        }
        foreach ([$i,$j] as $sq) {
            if (isset(self::ROOK[$sq])) $this->rights=str_replace(self::ROOK[$sq],'',$this->rights);
        }
        $this->board[$i]='.';
        $this->board[$j]=$promotion==='' ? $piece : ($this->white?strtoupper($promotion):$promotion);
    }

    function after(array $move): self {
        $next = clone $this;
        $next->apply(...$move);
        $next->white = !$this->white;
        return $next;
    }

    function key(array $legal): string {
        $ep = -1;
        foreach ($legal as [$i,$j]) {
            if ($j===$this->ep && strtolower($this->board[$i])==='p') $ep=$j;
        }
        return $this->board.(int)$this->white.$this->rights.$ep;
    }

    function dead(): bool {
        $minor=0;
        $colors=[];
        foreach (str_split(strtolower($this->board)) as $i=>$p) {
            if (str_contains('prq',$p)) return false;
            if ($p==='b') $colors[($i+intdiv($i,8))%2]=true;
            if ($p==='n' || $p==='b') $minor++;
        }
        return $minor<2 || (count($colors)===1 && stripos($this->board,'n')===false);
    }

    function notation(array $move,array $legal): string {
        [$i,$j,$c]=$move;
        $p=strtoupper($this->board[$i]);
        if ($p==='K' && abs($i-$j)===2) return $j>$i?'O-O':'O-O-O';
        $capture=$this->board[$j]!=='.' || ($p==='P' && $j===$this->ep);
        $src=self::square($i);
        $label=$p==='P' ? ($capture?$src[0]:'') : $p;
        if ($p!=='P') {
            $others=$file=$rank=false;
            foreach ($legal as [$a,$b]) {
                if ($a===$i || $j!==$b || $this->board[$a]!==$this->board[$i]) continue;
                $others=true;
                if ($a%8===$i%8) $file=true;
                if (intdiv($a,8)===intdiv($i,8)) $rank=true;
            }
            if ($others) $label.=!$file?$src[0]:(!$rank?$src[1]:$src);
        }
        return $label.($capture?'x':'').self::square($j).($c?'='.strtoupper($c):'');
    }
}
