function r = diagnose(system, outDir)
%DIAGNOSE Run one auto layout and print a report that can be pasted back.
%   r = simunanju.diagnose()        % current system, temp output folder
%   r = simunanju.diagnose(gcs, out)
%
%   Answers, for a model that came out badly:
%     - what the engine saw: blocks, lines, graph edges, and how many inputs
%       are fed by virtual blocks (Bus/From/Goto) that carry a signal without a
%       block-to-block line,
%     - what each candidate did and why it was rejected,
%     - what was finally published, or why nothing was.
%   Nothing is saved over your model; the tool already works on copies.
%
%   The printed block is deliberately compact so it can be copied into a bug
%   report whole.

arguments
    system = []
    outDir (1,1) string = string(fullfile(tempdir,'SimuNanjuDiagnose'))
end
if isempty(system), system = gcs; end
if ~isfolder(outDir), mkdir(outDir); end
scope = getfullname(get_param(system,'Handle'));
root = bdroot(scope);

fprintf('=== SimuNanju diagnose ===\n');
fprintf('release      : %s (SimuNanju %s)\n', version('-release'), simunanjuVersion());
fprintf('scope        : %s\n', scope);

% --- what the engine sees ---------------------------------------------------
bs = find_system(scope,'SearchDepth',1,'Type','block');
ls = find_system(scope,'SearchDepth',1,'FindAll','on','Type','line');
types = string(get_param(bs,'BlockType'));
virt = ["BusCreator","BusSelector","From","Goto","SignalConversion","Mux","Demux"];
fprintf('blocks       : %d (virtual %d: %s)\n', numel(bs), nnz(ismember(types,virt)), ...
    strjoin(cellstr(unique(types(ismember(types,virt)))),','));
fprintf('lines        : %d\n', numel(ls));
try
    g = simunanju.layout.buildGraph(scope);
    fprintf('graph        : %d core blocks, %d edges\n', numel(g.blocks), size(g.edges,1));
    fed = 0; tot = 0;
    for k = 1:numel(g.blocks)
        ph = get_param(g.blocks{k},'PortHandles');
        for p = reshape(ph.Inport,1,[])
            if p == -1, continue; end
            tot = tot + 1;
            l = get_param(p,'Line');
            if l <= 0, continue; end
            while get_param(l,'LineParent') ~= -1, l = get_param(l,'LineParent'); end
            sp = get_param(l,'SrcPortHandle');
            if isempty(sp) || sp <= 0, continue; end
            if any(strcmp(get_param(get_param(sp,'Parent'),'BlockType'), virt))
                fed = fed + 1;
            end
        end
    end
    fprintf('virtual-fed  : %d of %d core inputs\n', fed, tot);
catch ME
    fprintf('graph        : FAILED (%s)\n', ME.message);
end

% --- before -----------------------------------------------------------------
try
    b = simunanju.metrics.layoutMetrics(scope);
    fprintf('before       : overlaps %d, through %d, diagonal %d, crossing %d, bends %d, far-split %d, v-gap %d\n', ...
        b.numBlockOverlaps, b.numLinesCrossingBlocks, b.numNonOrthogonalSegments, ...
        b.numCrossings, b.numBends, b.numFarSplitPoints, b.maxVerticalGap);
    reportInvariants('before       ',b);
catch ME
    fprintf('before       : FAILED (%s)\n', ME.message);
    r = struct(); return
end

% --- run --------------------------------------------------------------------
t = tic;
try
    [selected,~]=simunanju.Context.diagramSelection(scope);
    fprintf('selection    : %d block(s) (0 = whole layer)\n',numel(selected));
    args={'Selection',cell2mat(selected),'OutputDir',outDir,'OpenPreview',false};
    if strcmp(get_param(root,'Dirty'),'on') || ~isfile(get_param(root,'FileName'))
        fprintf('input        : current unsaved diagram (not the disk file)\n');
        r=simunanju.previewCurrentDiagram(scope,args{:});
    else
        fprintf('input        : saved diagram\n');
        r=simunanju.previewLayout(scope,args{:},'ForceReevaluate',true);
    end
catch ME
    fprintf('run          : ERROR %s\n', ME.message);
    r = struct(); return
end
secs = toc(t);
fprintf('elapsed      : %.1fs\n', secs);
for k = 1:numel(r.trials)
    tr = r.trials(k);
    fprintf('candidate    : %-22s %-3s %s\n', tr.strategy, ...
        ternary(tr.accepted,'OK','-'), tr.reason);
    if ~isempty(tr.metrics)
        m = tr.metrics;
        fprintf('               overlaps %d, through %d, diagonal %d, crossing %d, bends %d, far-split %d, v-gap %d\n', ...
            m.numBlockOverlaps, m.numLinesCrossingBlocks, m.numNonOrthogonalSegments, ...
            m.numCrossings, m.numBends, m.numFarSplitPoints, m.maxVerticalGap);
        reportInvariants('             ',m);
    end
end
if r.accepted
    m = r.metrics;
    fprintf('published    : %s -> overlaps %d, through %d, diagonal %d, crossing %d, bends %d, far-split %d, v-gap %d\n', ...
        r.strategy, m.numBlockOverlaps, m.numLinesCrossingBlocks, ...
        m.numNonOrthogonalSegments, m.numCrossings, m.numBends, m.numFarSplitPoints, m.maxVerticalGap);
    reportInvariants('published    ',m);
    fprintf('output       : %s\n', r.file);
else
    fprintf('published    : NOTHING (%s)\n', r.reason);
end
fprintf('=== end ===\n');
end

function reportInvariants(prefix,m)
% Supplementary readability metrics. A non-zero value alone does not imply
% a failed quality gate. Names match simunanju.metrics.layoutMetrics fields.
fprintf('%s: anti %d, bulge %d, claw %d, off-grid %d/%d, split>80 %d, close-line %.0f, stacks %d, fb-self-x %d\n', ...
    [prefix 'routing'], val(m,'numAntiClockwiseEdges'), val(m,'numBulges'), ...
    val(m,'numTopPortClaws'), val(m,'numEastWestPortsOffGrid'), ...
    val(m,'numEastWestPorts'), val(m,'numSplitPointsBeyond80'), ...
    val(m,'totalTooSmallLineLineDistance'), val(m,'numStackingStacks'), ...
    val(m,'numSelfCrossingFeedbackLoops'));
end

function v = val(m,name)
v = NaN; if isstruct(m) && isfield(m,name) && isnumeric(m.(name)) && isscalar(m.(name)), v = m.(name); end
end

function v = simunanjuVersion()
v = '1.10.0';
end

function out = ternary(c,a,b)
if c, out = a; else, out = b; end
end
