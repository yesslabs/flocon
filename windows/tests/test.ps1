# Scénario de test joué sur les machines Windows de GitHub : lance Flocon.exe, le pilote, vérifie son état
# et prend une capture d'écran à chaque étape. Usage : powershell -File windows/tests/test.ps1 chemin\Flocon.exe
param([string]$exe)
$ErrorActionPreference = "Stop"
# une erreur arrête tout de suite le script, fenêtres de test comprises (sinon elles le gardent en vie)
trap { Write-Host $_; Write-Host $_.ScriptStackTrace; [Environment]::Exit(1) }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace W -Name U -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(IntPtr c, string t);
[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool repaint);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, int flags);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
'@
[W.U]::SetProcessDPIAware() | Out-Null
New-Item -ItemType Directory -Force shots | Out-Null
$ordre = Join-Path $env:TEMP "flocon-ordre.txt"
$etatF = Join-Path $env:TEMP "flocon-etat.txt"

function Vivant($quoi) { if (-not (Get-Process Flocon -ErrorAction SilentlyContinue)) { throw "Flocon s'est arrêté ($quoi)" } }
function Photo($nom) {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
    $bmp.Save("shots\$nom.png"); $g.Dispose(); $bmp.Dispose()
    Vivant $nom
}
function Ordre($quoi) { Set-Content -Path $ordre -Value $quoi -NoNewline; Start-Sleep -Milliseconds 700 }
# L'état que Flocon déclare : un dictionnaire (etat, flocons, rebords, neige_sol, neige_fenetres, fond_ok…)
function Etat($nom) {
    Remove-Item $etatF -ErrorAction SilentlyContinue
    Ordre "etat"
    $ligne = Get-Content $etatF
    Write-Host "[$nom] $ligne"
    Add-Content etats.txt "[$nom] $ligne"
    $d = @{}
    foreach ($p in $ligne -split " ") { $kv = $p -split "="; $d[$kv[0]] = $kv[1] }
    return $d
}
function Verifie($ok, $quoi) { if (-not $ok) { throw "ÉCHEC : $quoi" } else { Write-Host "ok : $quoi" } }
# Fenêtre de test ordinaire, tenue par un autre fil de ce script, que le test déplace ensuite de l'extérieur
function Fenetre($titre, $x, $y, $w, $h) {
    $ps = [powershell]::Create()
    [void]$ps.AddScript({ param($t, $x, $y, $w, $h)
        Add-Type -AssemblyName System.Windows.Forms
        $f = New-Object Windows.Forms.Form
        $f.Text = $t; $f.StartPosition = 'Manual'; $f.SetBounds($x, $y, $w, $h)
        [Windows.Forms.Application]::Run($f)
    }).AddArgument($titre).AddArgument($x).AddArgument($y).AddArgument($w).AddArgument($h)
    [void]$ps.BeginInvoke()
    Start-Sleep 4
    $hwnd = [W.U]::FindWindow([IntPtr]::Zero, $titre)
    Verifie ($hwnd -ne [IntPtr]::Zero) "la fenêtre « $titre » est ouverte"
    [W.U]::ShowWindow($hwnd, 1) | Out-Null   # au cas où la machine de test lance tout en caché
    # devant les autres fenêtres (la console de la machine de test), sans lui donner la main
    [W.U]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, 0x13) | Out-Null
    [W.U]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x13) | Out-Null
}
# La vraie souris : déplacée pas à pas, bouton gauche enfoncé (2) ou relâché (4)
function Souris($x, $y) { [W.U]::SetCursorPos($x, $y) | Out-Null; Start-Sleep -Milliseconds 25 }
function Glisse($x0, $y0, $x1, $y1) {
    $n = [int][math]::Max(1, ([math]::Abs($x1 - $x0) + [math]::Abs($y1 - $y0)) / 8)
    foreach ($i in 1..$n) { Souris ([int]($x0 + ($x1 - $x0) * $i / $n)) ([int]($y0 + ($y1 - $y0) * $i / $n)) }
}
function Bouton($quoi) { [W.U]::mouse_event($quoi, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 300 }
# Clique dans la neige du sol en $depart, roule la boule jusqu'à $fin, la porte au point de lâcher et la laisse tomber
function Boule($depart, $fin, $lacheX, $lacheY) {
    Souris $depart ($sol - 4); Start-Sleep -Milliseconds 600
    Bouton 2
    Glisse $depart ($sol - 4) $fin ($sol - 4)
    Glisse $fin ($sol - 4) $lacheX $lacheY
    Start-Sleep -Milliseconds 600
    Bouton 4
    Start-Sleep 2
}
function Bouge($titre, $x, $y, $w, $h) { [W.U]::MoveWindow([W.U]::FindWindow([IntPtr]::Zero, $titre), $x, $y, $w, $h, $true) | Out-Null }

# 1. tests internes et diagnostic
$p = Start-Process $exe -ArgumentList "--selftest" -Wait -PassThru
Verifie ($p.ExitCode -eq 0) "tests internes"
Start-Process $exe -ArgumentList "--diag", "$PWD\diag.txt" -Wait
Get-Content diag.txt

# 1b. sans clé de licence : Flocon la demande (les tests ont un passe-droit, FLOCON_TEST, retiré le temps de cette étape)
$secret = $env:FLOCON_TEST
Remove-Item Env:FLOCON_TEST -ErrorAction SilentlyContinue
Remove-Item HKCU:\Software\Flocon -Recurse -ErrorAction SilentlyContinue
New-Item HKCU:\Software\Flocon -Force | Out-Null
Set-ItemProperty HKCU:\Software\Flocon chat 1 -Type DWord   # le chat doit partir avec la neige à la fin de l'essai
Start-Process $exe -ArgumentList "--pilote"
Start-Sleep 6
Photo "0-cle-demandee"
Verifie ([W.U]::FindWindow([IntPtr]::Zero, "Flocon") -ne [IntPtr]::Zero) "la fenêtre de clé de licence est ouverte"

# 1c. essai gratuit : « Tester la neige » donne 30 secondes de neige, puis la fenêtre de clé revient
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
function Element($nom) {
    $c = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::NameProperty, $nom)
    [Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Descendants, $c)
}
$essai = Element "Try the snow"
Verifie ($essai -ne $null) "le bouton Tester la neige est présent"
$essai.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
Start-Sleep 12
Photo "0b-essai-neige"
Verifie ((Etat "essai").chat -eq "1") "le chat est là pendant l'essai"
Verifie ((Element "The trial is over") -eq $null) "pendant l'essai, pas de fenêtre de clé"
Start-Sleep 25
Photo "0c-essai-termine"
Verifie ((Element "The trial is over") -ne $null) "après 30 secondes, la fenêtre « L'essai est terminé » est revenue"
$e = Etat "essai-termine"
Verifie ($e.etat -eq "2" -and $e.chat -ne "1") "après l'essai, ni neige ni chat"
Verifie ((Get-ItemProperty HKCU:\Software\Flocon).chat -eq 1) "le réglage du chat est gardé"
Verifie ((Element "Try the snow") -eq $null) "pas de second essai sans relancer Flocon"
Stop-Process -Name Flocon -Force
Start-Sleep 2
$env:FLOCON_TEST = $secret

# 2. premier lancement : message de bienvenue
Remove-Item HKCU:\Software\Flocon -Recurse -ErrorAction SilentlyContinue
Start-Process $exe
Start-Sleep 8
Photo "1-accueil"
$w = [W.U]::FindWindow([IntPtr]::Zero, "Welcome to Flocon")
Verifie ($w -ne [IntPtr]::Zero) "la fenêtre de présentation est ouverte"
[W.U]::SetForegroundWindow($w) | Out-Null
[Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep 2
Photo "1b-accueil-suite"
Stop-Process -Name Flocon -Force
Start-Sleep 2
Remove-Item HKCU:\Software\Flocon -Recurse -ErrorAction SilentlyContinue
Start-Process $exe -ArgumentList "--langue", "fr"
Start-Sleep 8
Photo "1c-accueil-francais"
Verifie ([W.U]::FindWindow([IntPtr]::Zero, "Bienvenue dans Flocon") -ne [IntPtr]::Zero) "la présentation existe aussi en français"
Stop-Process -Name Flocon -Force
Start-Sleep 2
Remove-Item HKCU:\Software\Flocon -Recurse -ErrorAction SilentlyContinue

# 3. lancement normal, cadence au maximum, avec une fenêtre ouverte
New-Item HKCU:\Software\Flocon -Force | Out-Null
Set-ItemProperty HKCU:\Software\Flocon accueilli 1 -Type DWord
Set-ItemProperty HKCU:\Software\Flocon cadence 100 -Type DWord
Fenetre "Fenetre de test" 200 150 500 350
Start-Process $exe -ArgumentList "--pilote"
Start-Sleep 5
$e = Etat "depart"
Verifie ($e.etat -eq "0") "il neige"
Verifie ([int]$e.flocons -gt 100) "des flocons tombent ($($e.flocons))"
Verifie ($e.fond_ok -eq "1") "le calque des flocons est juste au-dessus du bureau"
Verifie ([int]$e.rebords -ge 1) "la fenêtre de test est reconnue"
Start-Sleep 45
Photo "2-neige-50s"
$e = Etat "50s"
Verifie ([int]$e.neige_fenetres -gt 0) "la neige se pose sur la fenêtre"
Verifie ([int]$e.neige_sol -gt 0) "la neige se pose en bas de l'écran"
$avant = [int]$e.neige_fenetres

# 4. fenêtre déplacée (la neige suit), puis rétrécie (ce qui dépasse tombe)
Bouge "Fenetre de test" 100 250 500 350
Start-Sleep 1
Photo "3-fenetre-deplacee"
$e = Etat "deplacee"
Verifie ([int]$e.neige_fenetres -ge $avant) "la neige est restée sur la fenêtre déplacée"
$avant = [int]$e.neige_fenetres
Bouge "Fenetre de test" 100 250 300 350
Start-Sleep -Milliseconds 300
Photo "4-fenetre-retrecie"
Start-Sleep 1
$e = Etat "retrecie"
Verifie ([int]$e.neige_fenetres -lt $avant) "la neige qui dépassait est tombée"

# 5. nouvelle fenêtre (sans neige au départ), puis la première fermée
Fenetre "Deuxieme fenetre" 620 300 300 250
Photo "5-nouvelle-fenetre"
$e = Etat "nouvelle"
Verifie ([int]$e.rebords -ge 2) "la deuxième fenêtre est reconnue"
[W.U]::PostMessage([W.U]::FindWindow([IntPtr]::Zero, "Fenetre de test"), 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
Start-Sleep 2
Photo "6-fenetre-fermee"
$e2 = Etat "fermee"
Verifie ([int]$e2.rebords -lt [int]$e.rebords) "la fenêtre fermée n'a plus de neige"

# 6. fenêtre réduite dans la barre des tâches, puis restaurée
[W.U]::ShowWindow([W.U]::FindWindow([IntPtr]::Zero, "Deuxieme fenetre"), 6) | Out-Null
Start-Sleep 2
$e3 = Etat "reduite"
Verifie ([int]$e3.rebords -lt [int]$e2.rebords) "la fenêtre réduite n'a plus de neige"
[W.U]::ShowWindow([W.U]::FindWindow([IntPtr]::Zero, "Deuxieme fenetre"), 9) | Out-Null
Start-Sleep 2

# 6b. fenêtre secouée : sa neige est projetée
Ordre "neige"
$e = Etat "avant-secousse"
$sol = [int]$e.sol
$avant = [int]$e.neige_fenetres
Verifie ($avant -gt 0) "la fenêtre a de la neige avant la secousse"
foreach ($i in 1..40) { Bouge "Deuxieme fenetre" (560 + 140 * ($i % 2)) 300 300 250; Start-Sleep -Milliseconds 60 }
Photo "6b-secousse"
Start-Sleep 2
$e = Etat "secousse"
Verifie ([int]$e.neige_fenetres -lt $avant - 150) "la secousse a fait tomber la neige de la fenêtre"
Bouge "Deuxieme fenetre" 620 300 300 250

# 6c. le curseur balaie la neige du sol
Ordre "neige"
Souris 100 ($sol - 60)
Glisse 100 ($sol - 60) 100 ($sol - 3)
Glisse 100 ($sol - 3) 900 ($sol - 3)
Photo "6c-balayage"
$e = Etat "balayage"
Verifie ([int]$e.creuse -gt 500) "le curseur a creusé la neige ($($e.creuse))"
Souris 500 300

# 6d. trois boules roulées à la souris puis empilées : un bonhomme
Ordre "neige"
Boule 150 450 300 ($sol - 60)
Photo "6d-boule-1"
$e = Etat "boule-1"
Verifie ($e.boules -eq "1") "une boule roulée dans la neige tient au sol"
Boule 600 800 300 ($sol - 110)
Photo "6e-boule-2"
Verifie ((Etat "boule-2").boules -eq "2") "la deuxième boule tient sur la première"
Boule 830 1000 300 ($sol - 170)
Photo "6f-bonhomme"
$e = Etat "bonhomme"
Verifie ($e.bonhommes -eq "1" -and $e.boules -eq "0") "trois boules empilées deviennent un bonhomme"
# un simple clic dans la neige, sans rouler : la boule fond
Souris 520 ($sol - 4); Start-Sleep -Milliseconds 600; Bouton 2; Bouton 4
Verifie ((Etat "clic").boules -eq "0") "une boule pas roulée fond"
Souris 500 300

# 6e. chasse-neige : il dégage le sol et renverse le bonhomme
Ordre "neige"
$avant = [int](Etat "avant-chasse").neige_sol
Ordre "chasse"
Start-Sleep 3
Photo "6g-chasse-neige"
Verifie ((Etat "chasse").chasse -eq "1") "le chasse-neige est parti"
Start-Sleep 12
Photo "6h-apres-chasse"
$e = Etat "apres-chasse"
Verifie ($e.chasse -eq "0") "le chasse-neige est reparti"
Verifie ($e.bonhommes -eq "0") "le chasse-neige a renversé le bonhomme"
Verifie ([int]$e.neige_sol -lt $avant * 0.5) "le chasse-neige a dégagé le sol"

# 6f. le chat : il se pose, saute sur une fenêtre ouverte par-dessus lui, retombe quand elle disparaît
Ordre "chat"
Start-Sleep 3
Photo "6i-chat"
Verifie ((Etat "chat").chat -eq "1") "le chat est là"
Ordre "pose 770 280"
Start-Sleep 1
$e = Etat "chat-pose"
Verifie ($e.chat_sur -eq "fenetre" -and [math]::Abs([int]$e.chat_y - 300) -lt 20) "le chat tient sur la fenêtre"
Photo "6j-chat-fenetre"
Fenetre "Fenetre du chat" 560 240 420 300
$e = Etat "chat-recouvert"
Photo "6k-chat-saute"
Verifie ($e.chat_sur -eq "fenetre" -and [math]::Abs([int]$e.chat_y - 240) -lt 20) "il a sauté sur la fenêtre ouverte par-dessus lui"
[W.U]::PostMessage([W.U]::FindWindow([IntPtr]::Zero, "Fenetre du chat"), 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
Start-Sleep 2
$e = Etat "chat-fermee"
Verifie ($e.chat_sur -eq "fenetre" -and [math]::Abs([int]$e.chat_y - 300) -lt 20) "fenêtre fermée : il retombe sur celle du dessous"
[W.U]::ShowWindow([W.U]::FindWindow([IntPtr]::Zero, "Deuxieme fenetre"), 6) | Out-Null
Start-Sleep 2
$e = Etat "chat-sol"
Verifie ($e.chat_sur -eq "sol" -and [math]::Abs([int]$e.chat_y - $sol) -lt 30) "fenêtre réduite : il retombe au sol"
Photo "6l-chat-sol"
# on le soulève, puis on le lâche
$x = [int]$e.chat_x; $y = [int]$e.chat_y - 25
Souris $x $y; Start-Sleep -Milliseconds 200; Bouton 2
Glisse $x $y $x ($y - 250)
$e = Etat "chat-tenu"
Photo "6m-chat-tenu"
Verifie ($e.chat_sur -eq "-" -and [int]$e.chat_y -lt $sol - 150) "la souris soulève le chat"
Bouton 4
Start-Sleep 2
Verifie ((Etat "chat-lache").chat_sur -ne "-") "lâché, il retombe sur ses pattes"
# un clic : il ronronne, avec des cœurs
Ordre ("pose 500 " + ($sol - 30))
Start-Sleep 1
$y = [int](Etat "chat-avant-clic").chat_y - 25
Souris 500 $y; Start-Sleep -Milliseconds 150
Bouton 2; Bouton 4; Start-Sleep -Milliseconds 500
Photo "6n-chat-ronronne"
Verifie ((Etat "chat-ronronne").chat_humeur -eq "Pet") "cliqué, il ronronne"
Ordre "off"
Start-Sleep 2
$e = Etat "chat-seul"
Photo "6o-chat-seul"
Verifie ($e.etat -eq "2" -and $e.chat -eq "1") "neige désactivée, le chat reste"
Ordre "sans-chat"
Start-Sleep 2
Photo "6p-sans-chat"
Verifie ((Etat "sans-chat").chat -ne "1") "le chat est parti"
Ordre "on"
[W.U]::ShowWindow([W.U]::FindWindow([IntPtr]::Zero, "Deuxieme fenetre"), 9) | Out-Null
Start-Sleep 2

# 7. verrouillage puis déverrouillage
Ordre "verrou"
Start-Sleep 2
Photo "7-verrouille"
Verifie ((Etat "verrou").etat -eq "2") "verrouillé : tout est arrêté"
Ordre "deverrou"
Start-Sleep 12
Photo "8-deverrouille"
Verifie ((Etat "deverrou").etat -eq "0") "déverrouillé : il neige de nouveau"

# 8. désactivation puis réactivation
Ordre "off"
Start-Sleep 2
Photo "9-desactive"
Verifie ((Etat "off").etat -eq "2") "désactivé : tout est arrêté"
Ordre "on"
Start-Sleep 12
Photo "10-reactive"
$e = Etat "on"
Verifie ($e.etat -eq "0" -and [int]$e.flocons -gt 100) "réactivé : il neige de nouveau"

# 9. maltraitance : ordres et déplacements en rafale
Ordre "chat"
foreach ($i in 1..8) {
    Ordre "off"; Ordre "on"; Ordre "verrou"; Ordre "deverrou"
    Bouge "Deuxieme fenetre" (100 + $i * 30) 200 (250 + $i * 40) 300
}
Start-Sleep 5
Photo "11-apres-rafale"
Verifie ((Etat "rafale").etat -eq "0") "encore en vie après la rafale"

# 10. consommation, puis quitter proprement et relancer
$proc = Get-Process Flocon
$cpu1 = $proc.TotalProcessorTime.TotalSeconds; Start-Sleep 10; $proc.Refresh()
$pct = [math]::Round(($proc.TotalProcessorTime.TotalSeconds - $cpu1) * 10 / [Environment]::ProcessorCount, 1)
"processeur : $pct % (sur $([Environment]::ProcessorCount) coeurs), mémoire : $([math]::Round($proc.WorkingSet64 / 1MB)) Mo" | Tee-Object cpu.txt
Ordre "quitter"
Start-Sleep 3
Verifie (-not (Get-Process Flocon -ErrorAction SilentlyContinue)) "Flocon se quitte proprement"
Start-Process $exe -ArgumentList "--pilote"
Start-Sleep 15
Photo "12-relance"
Verifie ((Etat "relance").etat -eq "0") "relancé : il neige"
Stop-Process -Name Flocon -Force
Write-Host "TOUT EST BON"
[Environment]::Exit(0)
