function rows=diag_crossings(models)
%DIAG_CROSSINGS Report actual, post-reload intersections on scrambled demos.
% Interface/internal partition the pairs. Return and branch flags overlap;
% a leftward destination is a routing hint, not evidence of a graph cycle.
arguments
    models (1,:) string = ["slrgex_fuelsys","slrgex_sf_car","slrgex_sf_climate_control", ...
        "slrgex_vdp","slrgex_f14"]
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos,'-end');
rows=struct('model',{},'status',{},'crossings',{},'interface',{},'internal',{},'returns',{},'branches',{},'pairs',{});
for m=models
    [f,cw]=diagnosticCopy(fullfile(demos,m+".slx"),true);
    h=load_system(f); owner=onCleanup(@()close_system(h,0));
    r=simunanju.previewLayout(h,'OutputDir',fileparts(f),'ForceReevaluate',true,'OpenPreview',false);
    clear owner
    row=struct('model',m,'status','no-output','crossings',NaN,'interface',NaN,'internal',NaN, ...
        'returns',NaN,'branches',NaN,'pairs',[]);
    if r.accepted
        pv=load_system(r.file); view=onCleanup(@()close_system(pv,0));
        [q,d]=simunanju.metrics.layoutMetrics(r.previewScope);
        assert(q.numCrossings==r.metrics.numCrossings && size(d.pairs,1)==q.numCrossings);
        row.pairs=simunanju.metrics.crossingDetails(r.previewScope,d);
        row.status='ok'; row.crossings=q.numCrossings;
        row.interface=nnz([row.pairs.interface]); row.internal=row.crossings-row.interface;
        row.returns=nnz([row.pairs.returning]); row.branches=nnz([row.pairs.branched]);
        fprintf('%-30s crossings %d = interface %d + internal %d; returning %d, branched %d\n', ...
            m,row.crossings,row.interface,row.internal,row.returns,row.branches);
        for k=1:numel(row.pairs)
            p=row.pairs(k);
            fprintf('  (%g,%g): %s x %s\n',p.xy,p.first.label,p.second.label);
        end
        clear view
    else
        fprintf('%s: NO OUTPUT (%s)\n',m,r.reason);
    end
    rows(end+1)=row; %#ok<AGROW>
    clear cw
end
end
