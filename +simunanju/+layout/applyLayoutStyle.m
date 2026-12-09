function changed = applyLayoutStyle(scope,relativeNames,style)
%APPLYLAYOUTSTYLE Apply an opt-in appearance policy to ONE layer of a trial copy.
%   changed = simunanju.layout.applyLayoutStyle(copyScope,relativeNames,style)
%   counts changed, verified properties, NOT selected blocks, attempted writes
%   or visible labels. Zero means no change. Never saves, renames, reroutes,
%   changes logging, sets a model-wide overlay or manufactures a signal label.
%   The caller owns the isolated copy; discard it on a setter/readback error.
%
%   Empty relativeNames = whole layer. Otherwise only exact relative paths of
%   direct children are selected; a signal tree needs its source AND every sink.
%   Paint only ordinary Inport/Outport blocks. For label display, opt in only
%   ordinary SubSystem and From producers verified in R2023b. Other producers,
%   incomplete trees and trees touching protected/unselected blocks are skipped.
%   A propagated label is only visible when Simulink has a name to propagate.
%
%   style must be a scalar struct; struct() is off. No other fields accepted:
%     InportColor, OutportColor - BackgroundColor, a Simulink named color:
%       black, white, red, green, blue, cyan, magenta, yellow, gray, lightBlue,
%       orange, darkGreen. RGB expressions and callbacks are not accepted.
%     ShowPropagatedSignals - 'off', 'on', or R2023b's 'all' alias for 'on'.
%   See simunanju.layout.styleSnapshot for verifying a copy against the source.
scope = getfullname(get_param(scope,'Handle'));
[before,goal] = simunanju.layout.styleSnapshot(scope,relativeNames,style);
changed = 0;
for i = 1:numel(before.blocks)
    b = before.blocks(i); want = goal.blocks(i).BackgroundColor;
    if ~isequal(b.BackgroundColor,want)
        path = [scope '/' b.Path];
        set_param(path,'BackgroundColor',want);
        assert(isequal(get_param(path,'BackgroundColor'),want),'simunanju:style:Readback', ...
            'BackgroundColor did not read back as requested on %s; discard the trial.',b.Path);
        changed = changed + 1;
    end
end
for i = 1:numel(before.outputs)
    out = before.outputs(i); want = goal.outputs(i).ShowPropagatedSignals;
    if ~isequal(out.ShowPropagatedSignals,want)
        ph = get_param([scope '/' out.Block],'PortHandles'); port = ph.Outport(out.Port);
        set_param(port,'ShowPropagatedSignals',want);
        assert(isequal(get_param(port,'ShowPropagatedSignals'),want),'simunanju:style:Readback', ...
            'ShowPropagatedSignals did not read back on %s output %d; discard the trial.',out.Block,out.Port);
        changed = changed + 1;
    end
end
if changed ~= 0
    assert(isequaln(simunanju.layout.styleSnapshot(scope),goal),'simunanju:style:Readback', ...
        'Actual layer style differs from its projection; discard the trial.');
end
end
