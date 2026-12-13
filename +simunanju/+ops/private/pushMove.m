function pushMove(ctx,before,caption,unmove,move)
% The native router may pick new taps on both sides of a hierarchy crossing.
% Rebind the history to the actual two layers, not to the new line handles.
% Native expansion sometimes shifts all neighbours by an off-grid offset.
% Round the displacement, not the block centre: the original pin row may
% have a nonzero phase (e.g. the top of a 14-pixel Inport is not on-grid).
for i=1:numel(before)
    s=before{i};
    for j=1:numel(s.blocks)
        b=s.blocks{j}; if getSimulinkBlockHandle(b)<=0,continue;end
        p=get_param(b,'Position'); delta=p(1:2)-s.pos(j,1:2);
        adjust=round(delta/5)*5-delta;
        if any(adjust),set_param(b,'Position',p+[adjust adjust]);end
    end
end
after=readLayers(before);
ctx.push(caption,@()replay(after,before,unmove),@()replay(before,after,move));
end

function states=readLayers(layers)
states=cellfun(@(s)captureWiring(s.scope),layers,'UniformOutput',false);
end

function replay(expected,goal,operation)
assert(isequaln(readLayers(expected),expected),'simunanju:move:Conflict', ...
    '移动涉及的图层已改变，未覆盖后续编辑。');
operation();
for k=1:numel(goal)
    restoreWiring(goal{k});
end
end
