function diag_no_output(model)
%DIAG_NO_OUTPUT Why does a model get no published layout at all?
arguments
    model (1,1) string = "slrgex_sltestTestSequenceDebouncerExample"
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos); %#ok<NASGU>
[f,cw]=diagnosticCopy(fullfile(demos,model + ".slx"),true);
work=fileparts(f);
h=load_system(f); owner=onCleanup(@()close_system(h,0)); name=get_param(h,'Name');
bs=find_system(name,'SearchDepth',1,'Type','block');
types=string(get_param(bs,'BlockType'));
[u,~,j]=unique(types); cnt=accumarray(j,1);
fprintf('%s: %d blocks\n',model,numel(bs));
for k=1:numel(u), fprintf('   %-18s %d\n',u(k),cnt(k)); end
ori=string(get_param(bs,'Orientation'));
fprintf('orientations: %s\n',strjoin(unique(ori),', '));
base_m=simunanju.metrics.layoutMetrics(name);
fprintf('scrambled: ov%d th%d no%d cx%d bn%d\n',base_m.numBlockOverlaps, ...
    base_m.numLinesCrossingBlocks,base_m.numNonOrthogonalSegments,base_m.numCrossings,base_m.numBends);
try
    r=simunanju.previewLayout(name,'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
    fprintf('accepted=%d reason=%s\n',r.accepted,r.reason);
    for k=1:numel(r.trials)
        t=r.trials(k);
        fprintf('  %-22s acc=%d %s\n',t.strategy,t.accepted,t.reason);
        if ~isempty(t.metrics)
            fprintf('     ov%d th%d no%d cx%d bn%d\n',t.metrics.numBlockOverlaps, ...
                t.metrics.numLinesCrossingBlocks,t.metrics.numNonOrthogonalSegments, ...
                t.metrics.numCrossings,t.metrics.numBends);
        end
    end
    fprintf('sweeps %d\n',numel(r.stability.history));
catch ME
    fprintf('ERROR %s\n',ME.message);
end
clear owner cw
end
