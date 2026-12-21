# Patterns et mini-notation

Les patterns vivent dans la pane patterns sous forme de lignes
`@dN "..."`. `"..."` est la mini-notation : un petit langage compact
pour les rythmes.

## Tokens

```
~              silence à ce pas
bd             nom de sample / synth
bd:2           la deuxième variante de bd
[bd hh]        un groupe : subdivise un pas en plusieurs
[bd, hh*2]     voix parallèles dans le même pas
<bd sn cp>     alterne : un token par cycle
<bd@3 sn>      avec des poids : bd tient 3 cycles d'un seul tenant, puis sn
<bd sn, hh cp oh>  voix empilées, chacune à son pas
<bd sn>*2      avance dans l'alternance : bd sn dans le même cycle
bd | sn | cp   tire un token au sort à chaque cycle
bd*4           répète dans le temps (4 coups pendant un pas)
bd*1.5         marche aussi avec des fractions
bd/2           étire : bd est joué un cycle sur deux
bd!3           réplique le pas : bd bd bd
bd ! !         idem, `!` seul réplique le pas précédent
bd@3 sn        poids : bd occupe 3 pas, sn 1
bd _ _ sn      idem (`_` ajoute un pas au précédent)
bd . hh hh     groupe : équivaut à [bd] [hh hh]
0 .. 7         intervalle : 0 1 2 3 4 5 6 7
{bd sn, hh*3}  polymètre : chaque voix garde son nombre de pas
{bd sn cp}%4   polymètre à 4 pas par cycle
bd(3,8)        euclidien : 3 coups répartis sur 8 pas
bd(3,8,2)      euclidien tourné : 3-sur-8 décalé de 2 pas
bd(-3,8)       négatif : l'inverse (les 5 pas que bd(3,8) laisse vides)
bd(<3 5>,8)    argument patterné : 3 coups un cycle, 5 le suivant
bd?            laisse tomber à 50 % (déterministe) ; sous `[bd sn]?` ou `hh*8?`, chaque coup tire pour soi
bd?0.3         probabilité personnalisée 0..1 (collée au `?` : `bd? 3` = deux pas)
1e3 2.5e-2     notation scientifique
c'maj          accord (voir « Notes, accords et arpèges »)
```

Les modificateurs se collent au pas : `bd*2` et non `bd *2`.

Tout se combine :

```
@d1 "<[bd*2] sn> ~ bd ~"
@d2 "hh(7,16)" |> gain(0.4)
```

## Chaîne d'effets (l'opérateur pipe)

Chaque ligne `@dN` est du Julia. `|>` enchaîne les combinateurs :

```
@d1 "bd hh sn hh" |> gain(0.8) |> lpf(2000) |> pan(0.3)
```

### Écriture façon Tidal (sans parenthèses)

Dans une ligne `@dN`, une fonction suivie de ses arguments séparés par des
espaces s'appelle toute seule, comme en Haskell :

```julia
@d1 n "0 3 7" |> s "superpiano" |> fast 2 |> gain 0.8
@d1 s "bd*2 [sn cp]" |> n "<0 3>"
@d1 every 4 rev "bd hh sn hh"
@d1 "bd hh sn hh" |> every 4 rev |> lpf 800
```

Règles : dans le groupe de tête, `f a b … x` vaut `f(a, b, …)(x)` (le
dernier jeton est le pattern) ; après un `|>`, `f a b` vaut `f(a, b)`. Une
fonction seule ou une valeur seule reste telle quelle. Une ligne qui ne
pose que des contrôles (`@d1 n "0 2 4"`) joue le son par défaut
(`Ressac._DEFAULT_SOUND[]`, `superpiano`). Les deux écritures se mélangent
librement : `@d1 n "0 3" |> s("bd") |> fast 2`. Un argument qui est
lui-même un appel garde ses parenthèses (`every 4 (fast(2)) "bd"` s'écrit
`every 4 fast(2) "bd"`).

Combinateurs disponibles :

**Transformations de pattern** (remodèlent le temps / les valeurs) :
- temps : `fast` `slow` `density` `hurry` `rev` `iter` `iterBack` `palindrome`
  `early` `late` `off` `swingBy` `swing` `fastGap` `compress` `zoom` `inside`
  `outside` `linger` `ply` `plyWith` `brak` `press` `pressBy` `truncp`
  `spaceOut` `rot`
- concaténation : `stack` `overlay` `cat` `slowcat` `append` `seq` `fastcat`
  `fastAppend` `timeCat` `ncat` `randcat` `wrandcat` `wedge`
- structure : `superimpose` `layer` `mask` `inv` `gate` `structPat`
  `substruct` `sew` `stitch` `euclid` `euclidInv` `euclidOff` `euclidFull`
  `chunk` `chunkBack` `shuffle` `scramble` `mono` `binary` `binaryN` `asciip`
  `necklace`
- conditionnel : `every` `every(n, décalage, f)` `whenmod` `when` `whenT`
  `within` `ifp` `sometimes` `sometimesBy` `often` `rarely` `always` `never`
  `almostAlways` `almostNever` `someCycles` `someCyclesBy` `degrade`
  `degradeBy` `unDegradeBy` `lastOf` `firstOf` `fix` `unfix` `contrast`
- choix : `select` `selectF` `pickF` `squeeze` `spread` `fastspread` `spreadf`
  `spreadChoose` `choose` `chooseBy` `wchoose` `wchooseBy` `fit`
- accords : `arp` `arpeggiate` `rolled` `rolledBy` `toScale`
- échos : `jux` `juxBy` `stut` `echo` `echoWith` `stutter` `ghost` `ghostWith`
- samples : `striate` `striateBy` `chopp` `slice` `splice` `bite` `chew`
  `randslice` `loopAt` `smash`
- signaux : `sine` `cosine` `tri` `saw` `square` `perlin` `rand_pat` `irand`
  `brand` `brandBy` `range_pat` `rangex` `segment` `smooth` `quantise` `runp`
  `scan`
- arrangement : `weave` `weaveWith` `ur`
- `pure` `silence`

**Arithmétique** : `+ - * / %` entre deux patterns (structure des deux
côtés, le `|+|` de Tidal), entre un pattern et un nombre, ou avec une
chaîne : `n(p"0 3" + "<0 12>")`, `n(p"0 3" + 12)`. Entre deux
ControlPatterns les clés numériques communes se combinent. En pipe :
`add(:n, 12)`, `sub`, `mul`.

**Enchaîner, empiler, tirer au sort** : les crochets de Julia disent la
forme, deux opérateurs font le reste. `+` reste l'arithmétique.

```julia
@d1 [p"bd*2" "hh sn"]          # côte à côte : dans UN cycle   (= fastcat)
@d1 [p"bd*2"; "hh sn"]         # l'un sous l'autre : un par cycle (= slowcat)
@d1 p"bd*2" & "hh*4"           # ensemble                        (= overlay / stack)
@d1 p"bd*2" | "cp*3"           # l'un OU l'autre, tiré au sort par cycle (= randcat)
```

Dès qu'un pattern est présent, les autres membres peuvent être des
chaînes ou des symboles.

**Structure d'un contrôle** : qui donne le rythme ? La gauche, comme le
`#` de Tidal : `"bd*4" |> n("0 1 2")` fait quatre coups qui lisent `n` à
leur attaque (0 0 1 2). Une exception garde l'idiome de Ressac : un son
sans rythme prend le rythme du contrôle, `:bd |> n("0 1 2")` fait trois
coups. `sampled(f)` impose la gauche même là (un seul coup) ; `both(f)`
découpe aux intersections, le `|>|` de Tidal (six coups), ce que `pump`
et `bend` font d'eux-mêmes.

`:doc <nom>` donne la description et des exemples de chacune ; la
livedoc les montre dès que le curseur est dans l'appel.

**Contrôles** (paramètres par événement, en chaîne `|>`) :
- `s` (`sound`) `n` `note` (`up`) `degree` `gain` `speed` `pan`
- `begin_` `end_` `unit` `cut` `orbit` `nudge` `loop` `squiz` `midinote`
  `channel` `dry`
- `lpf` (= `cutoff`) `hpf` (= `hcutoff`) `resonance` `hresonance` `bandq` `bandf`
- `room` `delay` `delaytime` `delayfeedback`
- `attack` `release` `hold` `sustain` `legato`
- `shape` `crush` `coarse` `vowel`
- `octave` `accelerate` `vibrato`
- `compress` `compressThreshold` `compressRatio`
- `pump(steps, depth)` — ducking de gain façon sidechain

Valeur numérique ou pattern : `gain(0.8)` est constant ; `gain("0.5 1
0.5 1")` varie au fil du cycle.

## Exemples de combinateurs

```julia
@d1 "bd hh sn hh" |> jux(rev)           # stéréo : gauche tel quel, droite inversée
@d1 "bd hh sn hh" |> sometimes(fast(2)) # un cycle sur deux en double vitesse
@d1 "hh*8" |> degradeBy(0.3)            # laisse tomber 30 % des coups (déterministe)
@d1 "bd hh sn hh" |> iter(4)            # tourne d'1/4 à chaque cycle
@d1 "bd hh sn hh" |> palindrome         # à l'endroit puis à l'envers
@d1 "bd hh sn hh" |> chunk(4, fast(2))  # un morceau par cycle passe en rapide
@d1 :pad |> pump(8, 0.7)                 # pompage sidechain 4 temps
```

## Notes, accords et arpèges

`n` et `note` acceptent des noms de notes comme Tidal (octave 5 = 0,
`s`/`#` dièse, `f`/`b` bémol) :

```julia
@d1 :pad |> n("c e g")           # 0 4 7
@d1 :pad |> n("cs5 df a4")       # 1 1 -3
```

Un accord s'écrit `racine'nom` dans la mini-notation : ses notes jouent
ensemble. Racine = nom de note ou nombre ; `chord_names()` liste les noms
(maj, min, dom7, min7, maj7, sus4, dim, aug, nine, m9, six, add9…).
Modificateurs Tidal : `'i` `'ii` renversements, `'o` ouvert, `'N` nombre
de notes.

```julia
@d1 :pad |> n("c'maj e'min a4'min7")
@d1 :pad |> n("0'dom7 5'maj")
@d1 :pad |> n("c'maj'ii")        # second renversement
```

`arp(mode)` égrène chaque accord dans son créneau : `up`, `down`,
`updown`, `downup`, `up&down`, `down&up`, `converge`, `diverge`,
`disconverge`, `pinkyup`, `pinkyupdown`, `thumbup`, `thumbupdown` ; le mode
peut être un pattern. `rolled` / `rolledBy(t)` décalent légèrement les
notes d'un accord comme une main sur un piano.

```julia
@d1 :pad |> n("c'maj e'min") |> arp("<up down>")
@d1 :pad |> n("c'maj7") |> arp("converge") |> fast(2)
@d1 :pad |> n("c'maj") |> rolled
```

## Variables : composer par morceaux

Une ligne du buffer qui n'est pas un `@dN` est du Julia ordinaire, et
`E` (tout évaluer) l'exécute avant les slots. On peut donc nommer des
morceaux et les réutiliser :

```julia
basse   = p"bd ~ bd bd"
accords = ["c'maj", "a4'min", "f'maj", "g'dom7"]
lent(p) = p |> slow(2) |> room(0.3)

@d1 basse |> gain(0.9)
@d2 :pad |> n(accords) |> arp("up") |> lent
@d3 basse |> fast(2) |> degradeBy(0.4)
```

`e` (évaluer le bloc sous le curseur) marche aussi sur une définition
seule : changer `basse` puis ré-évaluer les slots qui l'utilisent suffit.
`cps!(0.5)` posé en haut du buffer est appliqué par `E` comme le reste.

## Listes et suites Julia

Partout où un pattern est attendu, une liste ou un range Julia devient
une séquence d'un cycle :

```julia
@d1 :pad |> n(0:7)                    # 8 degrés montants
@d1 :pad |> n([0, 3, 7, 10])
@d1 "hh*8" |> lpf(range(400, 4000, length = 8))   # rampe linéaire
@d1 "hh*8" |> lpf(geom(200, 6000, 8))             # rampe géométrique
@d1 :pad |> n(2 .^ (0:3))             # tout le broadcast Julia marche
@d1 :pad |> n(reverse(0:7))
```

`geom(départ, arrivée, n)` donne une suite géométrique, l'échelle
naturelle des fréquences. Pour du linéaire, `range` de Julia suffit.

Une liste devient une **séquence** : tout tient dans un cycle, comme
`[…]`. Pour une **alternance**, un élément par cycle comme `<…>`, passe
par `slowcat` :

```julia
@d1 "hh*8" |> lpf(100:300:1000)            # 4 valeurs dans le cycle
@d1 "hh*8" |> lpf(slowcat(100:300:1000))   # 100, puis 400, puis 700…
@d1 :pad |> n(slowcat([0, 3, 7, 12]))      # un accord par cycle
```

## Gammes

`scale` transforme des degrés en demi-tons. Il lit `degree` s'il est
posé, sinon `n` — donc l'écriture courante marche telle quelle :

```julia
@d1 :pad |> n("0 2 4 6") |> scale(:minor)
@d1 :pad |> n(0:7) |> scale(:minor_pentatonic)
@d1 :pad |> degree("0 2 4") |> scale(:major)
```

`list_scales()` liste les gammes enregistrées, `lookup_scale(:major)`
en renvoie une. Au-delà du tempérament égal, Ressac sait construire des
gammes : `edo(:n19, 19)` (19 tons égaux), `from_ratios` (intonation
juste), `from_cents`, `bohlen_pierce`, `golden_meantone`,
`fibonacci_scale`, `stern_brocot`, `continued_fraction_scale`. On les
enregistre puis on les nomme :

```julia
register_scale!(edo(:n19, 19))
@d1 :pad |> n(0:6) |> scale(:n19)
```

`transpose_cents(50)` décale d'un quart de ton, `scale_stretch(g, 1.02)`
étire une gamme entière. `:doc scale` et `:doc edo` donnent le détail.

## `n` et `note` ne font pas la même chose

Comme dans Tidal :

- `n` choisit **quoi** jouer. Sur un sample c'est la variante (`n(3)`
  équivaut à `sn:3`) ; sur un synth c'est la note en demi-tons.
- `note` (alias `up`) **transpose** toujours en demi-tons. Sur un sample
  SuperDirt le fait en changeant la vitesse de lecture.

Donc `:cb |> n("0 3 7")` prend trois variantes de cowbell, alors que
`:cb |> note("0 3 7")` joue la même cowbell à trois hauteurs.

Un synth utilisateur ne reçoit la note que s'il déclare un paramètre de
hauteur (`freq` en général). Le titre de sa pane le dit :
`SON · monsynth · hauteur freq · durée sustain`. Sans `sustain`
déclaré, sa note ne s'arrête jamais toute seule — c'est ce qui laisse
une voix suspendue après un `:mute`.

## Rythme euclidien sur des notes

Les deux écritures marchent :

```julia
@d1 :pad |> n("0 3 7") |> euclid(3, 8)     # la mélodie sur 3-sur-8
@d1 :pad |> n("0 3 7 12") |> structPat("1 0 1 1")   # masque explicite
@d1 "pad(3,8)" |> n("0 3 7")               # rythme dans la mini-notation
```

`euclid(k, n)` prend la structure euclidienne et y verse les valeurs du
pattern ; `euclidInv` joue les pas vides, `euclidOff(k, n, r)` tourne.

## Slots

Chaque `@dN` enregistre un pattern dans le slot `dN`. Ré-évaluer le
même slot le remplace. Pour arrêter un slot, commente-le (`# @d1 ...`)
et `:e` ré-évalue (les slots mutes sont sautés). Ou `:mute d1` de
n'importe où.

## Voir un pattern

Comme dans Strudel, le visuel se demande là où le pattern s'écrit :

```
@d1 p"bd*2 [~ bd] bd ~" |> punchcard()
@d4 n("0 ~ 3 7 ~ 12 7 3") |> s("rezzbass") |> pianoroll()
@d5 n("<[0,4,7] [5,9,12]>") |> s("softpad") |> pitchwheel()
```

| | |
|---|---|
| `pianoroll()` | le rouleau : une barre par note, à sa hauteur et à sa longueur |
| `punchcard()` | la carte perforée : un point par note |
| `pitchwheel()` | la roue des hauteurs : le do en haut, l'accord qui sonne relié |
| `spiral()` | le cycle enroulé : un tour par cycle, l'aiguille où l'on en est |
| `scope()` | l'onde de la sortie générale (pas de ce slot seul) |

Aucun ne change ce qui joue. Le visuel s'ouvre **sous le slot**, sur la
largeur du texte, dès que la ligne est évaluée : le texte s'écarte pour
lui faire six lignes. C'est une image (kitty, ghostty, wezterm) ; ailleurs
rien ne s'ouvre.

Sous chaque slot qui joue s'ouvre aussi une rangée pour ses **réglages** :
une réglette par nombre connu (`gain`, `lpf`, `pan`…), celle du curseur
en orange — `+ - * /` et la molette la tirent. `:rangées` referme tout ça
et rend le texte serré.

## Des noms qui se suivent

```
base = 2
vite = base * 2
@d1 p"hh*4" |> fast(vite)
```

Change `base` et réévalue sa ligne (`e`) : `vite` est recalculé, puis le
slot repart. Ressac lit le texte comme un **calcul pur, de haut en bas** :
un bloc dépend d'un autre quand il lit un nom que l'autre définit, et `e`
reprend tout ce qui dépend du bloc évalué, de près ou de loin, une fois
chacun, dans l'ordre des dépendances. Les fonctions sont redéfinies, un son
est redéfini sans être joué. Le journal dit ce qui a été repris.

Un nom défini plusieurs fois a autant de versions, et un bloc lit celle
qui est juste au-dessus de lui :

```
n = 0
n = n + base        lit le n du dessus : toujours 0 + base
```

Quand `n` est repris, c'est toute sa chaîne qui est rejouée depuis `n = 0` :
évaluer dix fois donne dix fois le même résultat. Un `n = n + 1` sans
`n = …` au-dessus de lui n'a pas de valeur de départ dans le texte : il
n'entre pas dans le graphe, et Ressac refuse de l'évaluer (`e`, `E` ou par
cascade) en disant quoi écrire au-dessus.

## Ranger et rappeler des patterns

Un bloc qui sonne bien se range sous un nom, et se rappelle sur
n'importe quel slot :

```
:save jersey kick        range le bloc @dN sous le curseur, étiqueté « kick » (:keep aussi)
:recall jersey           le remet sur son slot d'origine et l'évalue
:recall jersey 5         le remet sur d5
Espace P                 la liste : / cherche, Entrée charge, 1-9 choisit le slot, x supprime
```

Les patterns vivent dans `plugins/user-patterns/<nom>.jl`, un fichier
texte par pattern avec ses étiquettes en en-tête : éditable à la main,
copiable d'une machine à l'autre. Rappeler sur un slot déjà occupé
remplace son bloc ; sinon le bloc est ajouté en fin de buffer.

Sur un bloc `@synth`, `:save` range le **son** (voir « Un son dans le
texte » dans le guide du DSL), pas un pattern.

`:save` prend le bloc entier, lignes `|>` comprises. C'est le pendant,
côté rythme, de la librairie de synths : on essaie beaucoup, on garde ce
qui marche, on le retrouve vite.

## Explorer des variations

`:vary` (ou `Espace V`) part du bloc sous le curseur et en propose huit
variantes : un pas de la mini-notation change, un maillon d'effet est
ajouté, retiré ou déréglé. Chaque candidat est vérifié avant d'être
proposé, donc tout ce qui s'affiche est jouable.

```
Espace / K    écouter la variante sur un slot d'écoute (d64), sans toucher aux slots joués
x             couper l'écoute
l             verrouiller une variante qui plaît (elle survit aux relances)
r             relancer une génération depuis les verrouillées
Entrée        remplacer le bloc de départ par la variante et l'évaluer
s             la ranger dans la bibliothèque
```

Le cycle est celui de l'exploration génétique des synths : on écoute, on
garde, on recroise. Les verrouillées restent en tête de liste d'une
génération à l'autre, et servent de graines aux suivantes.

## Snippets

`:snip` (ou `Espace I`) ouvre le sélecteur. Les catégories tournent avec
Tab : **rythme** · **mélodie** · **fx** · **track** · **genre** ·
**référence**.

Genres disponibles : jersey, footwork, garage, trap, dnb, techno, house,
breakcore, drill, dembow, boombap, lofi_hiphop, phonk, witch_house,
bossanova.

Snippets de référence (insèrent des fiches commentées dans le buffer) :
cheat_combinators, cheat_controls, cheat_mini, cheat_commands,
cheat_pipes, helpers_tour.

## Modèles Espace-leader

`Espace` en mode normal, puis une lettre : un modèle avec des trous
s'insère. Tab passe d'un champ à l'autre, `i` remplit, `u` annule. Le
popup which-key liste les lettres possibles.

Où ça atterrit : un maillon `|> …` va **en fin de ligne** du bloc courant
(après ses lignes `|>`), une ligne complète `@dN …` va **sous le bloc**,
avec le premier numéro de slot libre déjà rempli ; un fragment
(`rev`, `bd(3,8)`) s'insère au curseur. Sur une ligne vide, tout
s'insère sur place.

Pour se guider : `K` sur un mot ouvre sa fiche dans la pane DOC à côté
(`:doc gain` aussi), `:wiki patterns` ouvre cette page en pane, la barre
du bas suggère quoi faire sur une ligne vide ou après un `|>`, et `:e`
signale un nom de son inconnu.

| Touche      | Insère                                        |
|-------------|-----------------------------------------------|
| `Espace d`  | `@d$1 "$2"`                                   |
| `Espace g`  | `\|> gain($1)`                                |
| `Espace l`  | `\|> lpf($1)`                                 |
| `Espace h`  | `\|> hpf($1)`                                 |
| `Espace p`  | `\|> pan($1)`                                 |
| `Espace f`  | `\|> fast($1)`                                |
| `Espace s`  | `\|> slow($1)`                                |
| `Espace r`  | `\|> room($1)`                                |
| `Espace n`  | `\|> n("$1")`                                 |
| `Espace e`  | `\|> every($1, $2)`                           |
| `Espace m`  | `\|> mask("$1")`                              |
| `Espace D`  | `\|> delay($1) \|> delaytime($2) \|> ...`     |
| `Espace c`  | `\|> cat(["$1", "$2"])`                       |
| `Espace S`  | `\|> stack("$1", "$2")`                       |
| `Espace v`  | `rev`                                         |
| `Espace a`  | `\|> gain($1) \|> lpf($2) \|> room($3)`        |
| `Espace E`  | `$1($2,$3)` — token euclidien                 |
| `Espace R`  | `$1($2,$3,$4)` — euclidien tourné             |
| `Espace J`  | `@d$1 "bd(3,8)" \|> gain($2)` — jersey        |

Actions (ouvrent un modal) :

| Touche      | Ouvre                                         |
|-------------|-----------------------------------------------|
| `Espace b`  | `:browse` (tous les sons)                     |
| `Espace L`  | `:lib` (librairie de synths)                  |
| `Espace I`  | `:snip` (snippets)                            |
| `Espace w`  | `:wiki`                                       |
| `Espace P`  | les patterns rangés                           |
| `Espace V`  | les variations du bloc                        |
| `Espace ?`  | l'aide                                        |

## Raccourcis en ligne de commande — `:s<verbe>`

Des chaînes rapides, ajoutées à la ligne courante :

```
:sg0.9      → " |> gain(0.9)"
:sl2000     → " |> lpf(2000)"
:sf2        → " |> fast(2)"
:sr0.5      → " |> room(0.5)"
:st010110   → " |> gate(p\"0 1 0 1 1 0\")"
```

Variantes : `:sn<verbe>...` met le snippet sur une nouvelle ligne en
dessous (indentée), `:s<verbe>...N` ajoute un saut de ligne à la fin.
