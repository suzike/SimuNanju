function policy=previewPolicy(scope,opt)
% Construct a reproducible scope/strategy contract before touching any copy.
fullAuto=["channel-lanes","channel-keep-fit","channel-routed","channel-fit","channel-branches", ...
    "align-ports","port-layers","port-layers-pitch","port-layers-balanced","anchored-columns","lane-refine","route-only","direct-paths","best-local","fan-trunks"];
% Small scopes finish in a fraction of the candidate loads; all winners seen on
% real small models are in this subset.
smallAuto=["align-ports","port-layers","port-layers-pitch","port-layers-balanced","anchored-columns","lane-refine","route-only","best-local","fan-trunks"];
regionAuto=["selection-auto","selection-route","selection-refine"];
fullRefine=["align-ports","refine-routing","refine-align","refine-overlaps","fan-trunks"];
regionRefine=["selection-route","refine-align","selection-refine"];
allowed=unique([fullAuto,regionAuto,fullRefine,regionRefine,"selection-align","height-fit", ...
    "refine-height-fit","style-only","deconflict","separate-x","separate-y","collector-fit", ...
    "local-repair","fit-and-repair","paths-and-repair","axis-flow","port-layers-pitch","align-ports"]);
explicit=reshape(string(opt.Strategies),1,[]);
if ~all(ismember(explicit,allowed)),error('simunanju:preview:Strategy','存在未知的候选布局。');end
mode=opt.Mode;
if mode==""
    mode="auto";
    if ~isempty(explicit) && all(startsWith(explicit,"refine-") | ismember(explicit,["selection-refine","selection-align","selection-route"]))
        mode="refine";
    end
end
if ~ismember(mode,["auto","refine"]),error('simunanju:preview:Mode','Mode 须为 auto 或 refine。');end
height=opt.OptimizeBlockHeights;
if isempty(height), height=true;end % Both public actions can optimize heights; callers can explicitly turn it off.
if ~isscalar(height)||~(islogical(height)||isnumeric(height))||~isreal(height)||~ismember(height,[0 1])
    error('simunanju:preview:Heights','OptimizeBlockHeights 必须为 true 或 false。');
end
t=simunanju.layout.resolveLayoutTargets(scope,opt.Selection,opt.IncludeBlocksWithoutPorts);
if isempty(explicit)
    if mode=="auto"
        if t.restricted,modes=regionAuto;else
            if numel(t.names)<=40,modes=smallAuto;else,modes=fullAuto;end
        end
        % Do not silently straighten a deliberately leftward/vertical graph into
        % rightward columns. Non-port blocks without pins are not direction hints.
        direction=uniformDirection(scope,t.names);
        if ismember(direction,["left","up","down"])
            if t.restricted,modes=["axis-flow","selection-route","selection-refine"];
            else,modes=["axis-flow","route-only","local-repair"];end
        end
        if height, modes=["height-fit",modes];end
    else
        if t.restricted,modes=regionRefine;else,modes=fullRefine;end
        if height, modes=["refine-height-fit",modes];end
    end
else
    modes=explicit;
    if mode=="refine" && any(~ismember(modes,[fullRefine,regionRefine,"selection-align","refine-height-fit","style-only"]))
        error('simunanju:preview:Mode','改进布局不能调用任意全图重排策略。');
    end
    if t.restricted
        % Map whole-layer intent to the induced graph; NEVER run a whole-layer
        % writer just because selection contains a single block or no-port items.
        for k=1:numel(modes)
            v=modes(k);
            if ismember(v,["route-only","refine-routing","direct-paths"]), modes(k)="selection-route";
            elseif ismember(v,["refine-overlaps","local-repair","best-local","deconflict","separate-x","separate-y"]),modes(k)="selection-refine";
            elseif ismember(v,["anchored-columns","lane-refine","align-ports"]),modes(k)="selection-align";
            elseif ismember(v,["collector-fit","fit-and-repair","paths-and-repair"]),modes(k)="height-fit";
            elseif v~="axis-flow" && ismember(v,fullAuto),modes(k)="selection-auto";
            end
        end
    end
end
if opt.ApplyStyle && ~isempty(fieldnames(opt.Style)),modes=[modes,"style-only"]; end
policy=struct('mode',char(mode),'restricted',t.restricted,'requested',t.requested, ...
    'names',t.names,'excluded',t.excluded,'optimizeHeight',logical(height),'modes',unique(modes,'stable'));
end

function direction=uniformDirection(scope,names)
% A portless document block has no data-flow direction. Do not let it veto
% the orientation of a connected layer. Mixed connected diagrams are unknown.
direction=""; if isempty(names),return;end
paths=cellstr(string(scope)+"/"+names(:)); orientation=get_param(paths,'Orientation');
if all(strcmp(orientation,'right')),direction="right";return;end
pins=get_param(paths,'PortHandles');
active=~cellfun(@(p)isempty(p.Inport)&&isempty(p.Outport),pins);
choices=unique(string(orientation(active)));
if nnz(active)>=3 && isscalar(choices),direction=choices;end
end
