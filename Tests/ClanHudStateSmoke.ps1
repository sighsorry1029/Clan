#requires -Version 7.0
<#
Exercises production HUD state/input/Tick/position methods with Unity substitutes,
and the production settings conversion with the real BepInEx config parser on
temporary files. Does not render Unity UI or modify a live game configuration.
#>
[CmdletBinding()]
param([string]$BepInExAssembly = 'C:\Program Files (x86)\Steam\steamapps\common\Valheim\BepInEx\core\BepInEx.dll')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$hud = (Get-Content (Join-Path $root 'ClanHud.cs') -Raw).Replace("`r`n", "`n")
$plugin = Get-Content (Join-Path $root 'Plugin.cs') -Raw
function Block([string]$source, [string]$declaration) {
    $start = $source.IndexOf($declaration, [StringComparison]::Ordinal)
    if ($start -lt 0) { throw "Missing production declaration: $declaration" }
    $open = $source.IndexOf('{', $start); $depth = 0
    for ($i = $open; $i -lt $source.Length; $i++) {
        if ($source[$i] -eq '{') { $depth++ }
        if ($source[$i] -eq '}') {
            $depth--
            if ($depth -eq 0) { return $source.Substring($start, $i-$start+1) }
        }
    }
    throw "Unterminated production declaration: $declaration"
}
$ns = 'ClanHudSmoke_' + [guid]::NewGuid().ToString('N')
$methods = @(
    'private static void HandleToggleShortcut()',
    'private static bool IsToggleShortcutBlocked()',
    'private static void TogglePlayerListCollapsed()',
    'private static bool IsPlayerListCollapsed()',
    'private static void OnHudStateChanged(',
    'private static void ApplyConfiguredPosition()',
    'private static Vector2 SanitizeNormalizedPosition(',
    'public static void Tick()',
    "private static bool ShouldShow(`n        ClanClientSnapshot snapshot,"
) | ForEach-Object { Block $hud $_ }
$enum = Block $plugin 'public enum HudDisplayState'
$key = Block $plugin 'public static bool IsKeyDown('
$positionUpgrade = Block $plugin 'if (ClanHudPosition.Value == new Vector2(-1f, -1f))'
$defaultPosition = [regex]::Match($hud, 'internal static readonly Vector2 DefaultNormalizedPosition = [^;]+;').Value
if (!$defaultPosition) { throw 'Missing production HUD position default' }
foreach ($sign in @('+=', '-=')) {
    if (!$hud.Contains("ClanPlugin.ClanHudState.SettingChanged $sign OnHudStateChanged;")) { throw 'Unbalanced HUD state subscription' }
}
$fixture = @'
#nullable enable
#pragma warning disable CS0649, CS0414, CS8622
using System;
using System.Linq;
using System.Collections.Generic;
using ClanHud = NS.Harness;
namespace NS {
public enum KeyCode { None, F7, F8, W, LeftControl }
public static class Input {
    public static HashSet<KeyCode> Down = new(), Held = new();
    public static bool GetKeyDown(KeyCode k) => Down.Contains(k);
    public static bool GetKey(KeyCode k) => Held.Contains(k);
}
public readonly struct KeyboardShortcut {
    public readonly KeyCode MainKey; public readonly KeyCode[] Modifiers;
    public KeyboardShortcut(KeyCode key, params KeyCode[] modifiers) { MainKey=key; Modifiers=modifiers; }
}
public static class Keys { KEY_METHOD }
public class Setting<T> {
    private T value; public event EventHandler? SettingChanged;
    public Setting(T initial) { value=initial; }
    public T Value { get => value; set { if (!Equals(this.value,value)) { this.value=value; SettingChanged?.Invoke(this,EventArgs.Empty); } } }
}
public static class ClanPlugin {
    STATE_ENUM
    public static Setting<HudDisplayState> ClanHudState = new(HudDisplayState.Expanded);
    public static Setting<KeyboardShortcut> ClanHudToggleShortcut = new(new(KeyCode.F7));
    public static Setting<Vector2> ClanHudPosition = new(new(0.015f,0.32f));
}
public class GameObject {
    public bool activeInHierarchy=true; public Transform transform = null!; public object? SelectedInput;
    public T? GetComponentInParent<T>() where T:class => SelectedInput as T;
    public void SetActive(bool active) => activeInHierarchy=active;
}
public class Transform { public GameObject gameObject = new(); public Transform? parent; }
public class RectTransform : Transform { }
public class Camera { }
public static class Canvas { public static void ForceUpdateCanvases() { } }
public static class ClanUiFactory { public static Camera? GetCanvasCamera(RectTransform rect)=>null; }
public class Component { public GameObject gameObject = new(); }
public class TMP_InputField { }
public class InputField { }
public class EventSystem { public static EventSystem? current; public GameObject? currentSelectedGameObject; }
public static class Time { public static int frameCount; public static float realtimeSinceStartup; }
public readonly record struct Vector2(float x,float y) { public static Vector2 zero => new(0,0); }
public readonly record struct Rect(float xMin,float yMin,float width,float height) {
    public float yMax => yMin+height; public Vector2 center => new(xMin+width/2,yMin+height/2);
}
public static class Mathf { public static float Clamp01(float v) => Math.Clamp(v,0,1); }
public class Player {
    public static Player? m_localPlayer=new(); public bool Dead, Teleporting, Cutscene;
    public bool IsDead()=>Dead; public bool IsTeleporting()=>Teleporting; public bool InCutscene()=>Cutscene;
}
public class ZNet { public static ZNet? instance=new(); public bool Dedicated; public bool IsDedicated()=>Dedicated; }
public class Game { public static Game? instance; public bool Respawn, Shutdown;
    public bool WaitingForRespawn()=>Respawn; public bool IsShuttingDown()=>Shutdown; }
public class Hud { public static Hud? instance; public Component? m_loadingScreen;
    public static bool Piece,Radial; public static bool IsPieceSelectionVisible()=>Piece; public static bool InRadial()=>Radial; }
public static class DemoMode { public static bool Enabled; }
public static class Console { public static bool Visible; public static bool IsVisible()=>Visible; }
public static class TextInput { public static bool Visible; public static bool IsVisible()=>Visible; }
public static class Menu { public static bool Visible; public static bool IsVisible()=>Visible; }
public static class Minimap { public static bool Open, Text; public static bool IsOpen()=>Open; public static bool InTextInput()=>Text; }
public static class StoreGui { public static bool Visible; public static bool IsVisible()=>Visible; }
public static class UnifiedPopup { public static bool Visible; public static bool WasVisibleThisFrame()=>Visible; }
public static class PlayerCustomizaton { public static bool Visible; public static bool IsBarberGuiVisible()=>Visible; }
public class ReportUser { public static ReportUser? instance; public bool IsReportUserWindowActive()=>true; }
public class Chat { public static Chat? instance; public bool HasFocus()=>true; }
public static class ClanPanelController { public static bool OwnsFocusedTextInput; }
public class SplitDialog { public bool IsActive=true; }
public class InventoryGui {
    public static InventoryGui? instance; public static bool Visible; public static bool IsVisible()=>Visible;
    public SplitDialog? m_splitDialog; public Component? m_variantDialog;
    public bool IsSkillsPanelOpen,IsTextPanelOpen,IsTrophisPanelOpen,IsAchievementsPanelOpen;
}
public class ClanClientSnapshot { public bool HasClan=true; public string ClanId="test"; }
public static class ClanRpc { public static ClanClientSnapshot CurrentSnapshot=new(); public static int Requests;
    public static void RequestHudSnapshot(string id) => Requests++; }
public static class Harness {
    DEFAULT_POSITION
    private static int _lastShortcutFrame=-1, Checks, Refreshes, Animations, Rebuilds;
    private static float _nextRequestTime; private const float RequestIntervalSeconds=0.5f;
    private enum HudPointerMode { None,Drag } private static HudPointerMode _pointerMode;
    private static Transform? Parent, _trackedHudParent; private static bool _lastHudParentActive;
    private static Vector2 _lastHudParentSize;
    private static GameObject? _root;
    private static RectTransform? _rootRect;
    private static Rect SafeArea; private static Vector2 Placed; private static int Clamps;
    private static Transform? GetHudParent()=>Parent;
    private static void Rebuild() { Rebuilds++; _root=new() { transform=new() { parent=Parent } }; }
    private static bool HudParentEnvironmentChanged(Transform parent)=>false;
    private static bool ScreenEnvironmentChanged()=>false;
    private static bool ReconcileVisibility()=>ShouldShow(ClanRpc.CurrentSnapshot,Parent);
    private static void UpdateHeaderRaycastState() { }
    private static void HandleHudPointerInput() { }
    private static void CancelPointerInteraction(bool saveDrag,bool restoreChatFocus) { _pointerMode=HudPointerMode.None; }
    private static void RefreshCollapseButton() { }
    private static void Refresh() { Refreshes++; }
    private static Rect GetSafeArea()=>SafeArea;
    private static void SetRootPivotScreenPosition(RectTransform parent,Vector2 position,Camera? camera) { Placed=position; }
    private static void ClampToSafeArea(RectTransform parent,Rect area,Camera? camera) { Clamps++; }
    private static void UpgradePosition() { var ClanHudPosition=ClanPlugin.ClanHudPosition; POSITION_UPGRADE }
    private static void AnimateSlowHealth() { Animations++; }
    private static bool IsFinite(float v)=>!float.IsNaN(v)&&!float.IsInfinity(v);
    METHODS
    private static void Check(bool value,string label) { Checks++; if(!value) throw new Exception(label); }
    private static void Reset() {
        ClanPlugin.ClanHudState=new(ClanPlugin.HudDisplayState.Expanded);
        ClanPlugin.ClanHudState.SettingChanged+=OnHudStateChanged;
        ClanPlugin.ClanHudToggleShortcut=new(new(KeyCode.F7));
        ZNet.instance=new(); Player.m_localPlayer=new(); Game.instance=null; Hud.instance=null;
        Hud.Piece=Hud.Radial=DemoMode.Enabled=Console.Visible=TextInput.Visible=Menu.Visible=false;
        Minimap.Open=Minimap.Text=StoreGui.Visible=UnifiedPopup.Visible=PlayerCustomizaton.Visible=false;
        ReportUser.instance=null; Chat.instance=null; ClanPanelController.OwnsFocusedTextInput=false;
        InventoryGui.instance=new(); InventoryGui.Visible=false; EventSystem.current=null;
        Input.Down.Clear(); Input.Held.Clear(); Parent=new(); _root=null; _rootRect=null; _nextRequestTime=0;
        _lastShortcutFrame=-1; Refreshes=Animations=Rebuilds=ClanRpc.Requests=0; ClanRpc.CurrentSnapshot=new();
        Time.frameCount++; Time.realtimeSinceStartup=0;
    }
    private static void Press(params KeyCode[] keys) { Input.Down.Clear(); foreach(var k in keys) Input.Down.Add(k); Time.frameCount++; HandleToggleShortcut(); }
    public static int Run() {
        foreach(bool open in new[]{false,true}) {
            Reset(); InventoryGui.Visible=open; Input.Held.Add(KeyCode.W);
            Press(KeyCode.F7); Check(IsPlayerListCollapsed(),"F7 collapses while moving; inventory="+open);
            HandleToggleShortcut(); Check(Refreshes==1,"No repeated transition in one frame");
            Input.Held.Add(KeyCode.F7); Press(); Check(Refreshes==1,"Holding key does not repeat");
            Press(KeyCode.F7); Check(ClanPlugin.ClanHudState.Value==ClanPlugin.HudDisplayState.Hidden,"Second press hides");
            Parent=null; Press(KeyCode.F7); Check(ClanPlugin.ClanHudState.Value==ClanPlugin.HudDisplayState.Expanded,"Restore without HUD objects");
            Check(Refreshes==3,"Each key transition refreshes once");
        }
        Reset(); ClanPlugin.ClanHudToggleShortcut.Value=new(KeyCode.F8,KeyCode.LeftControl);
        Press(KeyCode.F7); Check(Refreshes==0,"Old key disabled after rebind");
        Press(KeyCode.F8); Check(Refreshes==0,"Modifier required");
        Input.Held.Add(KeyCode.LeftControl); Press(KeyCode.F8); Check(IsPlayerListCollapsed(),"Modified binding works");
        ClanPlugin.ClanHudToggleShortcut.Value=new(KeyCode.None); Press(KeyCode.F7,KeyCode.F8);
        Check(Refreshes==1,"None disables shortcut");
        foreach(var state in new[]{ClanPlugin.HudDisplayState.Hidden,ClanPlugin.HudDisplayState.Expanded,ClanPlugin.HudDisplayState.Collapsed}) {
            int before=Refreshes; ClanPlugin.ClanHudState.Value=state;
            Check(Refreshes==before+1,"Config change refreshes immediately with key unset");
            Check(ShouldShow(ClanRpc.CurrentSnapshot,Parent)==(state!=ClanPlugin.HudDisplayState.Hidden),"Config determines visibility");
        }
        TogglePlayerListCollapsed(); Check(!IsPlayerListCollapsed(),"Mouse arrow expands");
        TogglePlayerListCollapsed(); Check(IsPlayerListCollapsed(),"Mouse arrow collapses without hiding");
        Action[] block = {
            ()=>ZNet.instance=null, ()=>ZNet.instance!.Dedicated=true, ()=>Player.m_localPlayer=null,
            ()=>Player.m_localPlayer!.Dead=true, ()=>Player.m_localPlayer!.Teleporting=true, ()=>Player.m_localPlayer!.Cutscene=true,
            ()=>Game.instance=new(){Respawn=true}, ()=>Game.instance=new(){Shutdown=true}, ()=>Hud.instance=new(){m_loadingScreen=new()},
            ()=>DemoMode.Enabled=true, ()=>Console.Visible=true, ()=>TextInput.Visible=true, ()=>Menu.Visible=true,
            ()=>Minimap.Open=true, ()=>Minimap.Text=true, ()=>StoreGui.Visible=true, ()=>UnifiedPopup.Visible=true,
            ()=>PlayerCustomizaton.Visible=true, ()=>Hud.Piece=true, ()=>Hud.Radial=true, ()=>ReportUser.instance=new(),
            ()=>Chat.instance=new(), ()=>ClanPanelController.OwnsFocusedTextInput=true,
            ()=>InventoryGui.instance!.m_splitDialog=new(), ()=>InventoryGui.instance!.m_variantDialog=new(),
            ()=>InventoryGui.instance!.IsSkillsPanelOpen=true, ()=>InventoryGui.instance!.IsTextPanelOpen=true,
            ()=>InventoryGui.instance!.IsTrophisPanelOpen=true, ()=>InventoryGui.instance!.IsAchievementsPanelOpen=true,
            ()=>EventSystem.current=new(){currentSelectedGameObject=new(){SelectedInput=new TMP_InputField()}},
            ()=>EventSystem.current=new(){currentSelectedGameObject=new(){SelectedInput=new InputField()}}
        };
        for(int i=0;i<block.Length;i++) {
            Reset(); InventoryGui.Visible=true; block[i](); Press(KeyCode.F7);
            Check(Refreshes==0,"Blocked input context "+i);
            Reset(); Press(); Check(Refreshes==0,"No delayed input "+i);
        }
        Reset(); Tick(); Check(ClanRpc.Requests==1&&Animations==1,"Expanded HUD requests health");
        int rebuilds=Rebuilds;
        foreach(var state in new[]{ClanPlugin.HudDisplayState.Hidden,ClanPlugin.HudDisplayState.Collapsed}) {
            ClanPlugin.ClanHudState.Value=state; Time.realtimeSinceStartup++; Tick();
            Check(ClanRpc.Requests==1&&Animations==1,"Hidden/collapsed skips health work");
            Check(Rebuilds==rebuilds,"State change does not recreate HUD");
        }
        ClanPlugin.ClanHudState.Value=ClanPlugin.HudDisplayState.Hidden; Input.Down.Add(KeyCode.F7); Time.frameCount++; Tick();
        Check(ClanRpc.Requests==2&&Animations==2,"Tick restores hidden HUD and refreshes health immediately");
        Check(DefaultNormalizedPosition==new Vector2(0.015f,0.32f),"Original left-side default restored");
        ClanPlugin.ClanHudPosition.Value=new(-1,-1); UpgradePosition();
        Check(ClanPlugin.ClanHudPosition.Value==DefaultNormalizedPosition,"Former automatic-position value restores original default");
        foreach(var area in new[]{new Rect(0,0,1920,1080),new Rect(40,20,1200,700)}) foreach(var saved in new[]{DefaultNormalizedPosition,new Vector2(0.4f,0.15f),new Vector2(0.8f,0.7f)}) {
            ClanPlugin.ClanHudPosition.Value=saved; UpgradePosition();
            Check(ClanPlugin.ClanHudPosition.Value==saved,"Custom position unchanged by upgrade");
            SafeArea=area; _rootRect=new(){parent=new RectTransform()}; int clamps=Clamps;
            ApplyConfiguredPosition();
            Check(Math.Abs(Placed.x-(area.xMin+area.width*saved.x))<0.001f,"Saved left coordinate unchanged");
            Check(Math.Abs(Placed.y-(area.yMax-area.height*saved.y))<0.001f,"Saved top coordinate unchanged");
            Check(Clamps==clamps+1,"Placement still invokes safe-area clamping");
        }
        Check(SanitizeNormalizedPosition(new(float.NaN,0))==DefaultNormalizedPosition,"Invalid position uses restored default");
        Check(SanitizeNormalizedPosition(new(4,-2))==new Vector2(1,0),"Fixed coordinates still clamp");
        return Checks;
    }
}
}
'@
$fixture = $fixture.Replace('NS', $ns).Replace('STATE_ENUM', $enum).Replace('KEY_METHOD', $key).Replace('METHODS', ($methods -join "`n")).Replace('DEFAULT_POSITION', $defaultPosition).Replace('POSITION_UPGRADE', $positionUpgrade)
Add-Type -TypeDefinition $fixture
$type = "$ns.Harness" -as [type]
$checks = $type::Run()

# Test the real BepInEx parser/binder and persisted state, without loading Clan/Unity.
Add-Type -Path $BepInExAssembly
$migration = Block $plugin 'private static HudDisplayState ReadInitialHudState('
$toggle = Block $plugin 'public enum Toggle'
$configFixture = @"
using System;
using BepInEx.Configuration;
namespace $ns.Config {
public static class Subject {
$enum
$toggle
$migration
public static ConfigEntry<HudDisplayState> Bind(ConfigFile config) {
    var initial = ReadInitialHudState(config);
    var state = config.Bind("2 - UI", "Clan HUD State", HudDisplayState.Expanded);
    state.Value = initial;
    return state;
}
}
public static class Extensions { public static bool IsOn(this Subject.Toggle value) => value == Subject.Toggle.On; }
}
"@
$configReferences = @($BepInExAssembly) + @(Get-ChildItem (Join-Path $PSHOME 'ref') -Filter '*.dll' | ForEach-Object FullName)
Add-Type -TypeDefinition $configFixture -ReferencedAssemblies $configReferences
$subject = "$ns.Config.Subject" -as [type]
$cases = @(
    @('', 'Expanded'),
    @("Show Clan Member HUD = Off`nClan HUD Player List Collapsed = Off", 'Hidden'),
    @("Show Clan Member HUD = Off`nClan HUD Player List Collapsed = On", 'Hidden'),
    @("Show Clan Member HUD = On`nClan HUD Player List Collapsed = On", 'Collapsed'),
    @("Show Clan Member HUD = On`nClan HUD Player List Collapsed = Off", 'Expanded'),
    @("Clan HUD State = Expanded`nShow Clan Member HUD = Off", 'Expanded'),
    @('Clan HUD State = Hidden', 'Hidden'),
    @('Clan HUD State = Collapsed', 'Collapsed'),
    @('Clan HUD State = unknown', 'Expanded')
)
foreach ($case in $cases) {
    $path = Join-Path ([IO.Path]::GetTempPath()) ('ClanHudConfig-' + [guid]::NewGuid().ToString('N') + '.cfg')
    try {
        $original = "[2 - UI]`n$($case[0])`nClan HUD Position = saved-position`n[Other]`nPreserve = value`n"
        [IO.File]::WriteAllText($path, $original)
        $config = [BepInEx.Configuration.ConfigFile]::new($path, $false)
        $config.SaveOnConfigSet = $false
        $state = $subject::Bind($config)
        if ($state.Value.ToString() -ne $case[1] -or $state.DefaultValue.ToString() -ne 'Expanded') { throw "Incorrect migration/reset default: $($case[0])" }
        if ([IO.File]::ReadAllText($path) -ne $original) { throw 'Migration wrote a partial config' }
        $config.Save()
        $saved = [IO.File]::ReadAllText($path)
        if ($saved -match 'Show Clan Member HUD|Clan HUD Player List Collapsed' -or $saved -notmatch 'Clan HUD Position = saved-position' -or $saved -notmatch 'Preserve = value') { throw 'Legacy entries remain or unrelated settings changed' }
        $again = [BepInEx.Configuration.ConfigFile]::new($path, $false)
        $again.SaveOnConfigSet = $false
        if ($subject::Bind($again).Value.ToString() -ne $case[1]) { throw 'HUD state did not persist' }
        [IO.File]::WriteAllText($path, "[2 - UI]`nClan HUD State = Hidden")
        $config.Reload()
        if ($state.Value.ToString() -ne 'Hidden') { throw 'Live config reload did not update HUD state' }
        $checks += 5
    } finally { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path } }
}
"PASS: $checks HUD state/input/Tick/placement and real BepInEx config checks. Unity rendering and in-game input remain untested."
