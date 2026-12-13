function rows=run_release_checks(outDir)
%RUN_RELEASE_CHECKS Supplemental integration cases outside the layout gate.
% Only use an isolated -batch session. Do not change desktop preferences.
arguments
    outDir (1,1) string = string(tempname)
end
assert(batchStartupOptionUsed && strcmp(version('-release'),'2023b'),'Run release checks in R2023b -batch.');
tests=fileparts(mfilename('fullpath')); root=fileparts(tests);
old=path; restorePath=onCleanup(@()path(old)); state=rng; restoreRng=onCleanup(@()rng(state));
addpath(root,tests,fullfile(tests,'helpers'),'-begin');
assert(startsWith(which('simunanju.actions.registry'),root),'Wrong toolbox on path.');
[record,runDir]=startTestEvidence(outDir,'release_checks');
names={'test_adjust_and_reports','test_analysis_and_straighten','test_complex_ports', ...
    'test_create_bus','test_create_inmap','test_cross_hierarchy','test_cross_hierarchy_remove', ...
    'test_goto_cross_system','test_goto_from_conversion','test_higher_level_signals', ...
    'test_history_lifecycle','test_isolated_preview','test_match_block_size','test_merge_bus_selectors', ...
    'test_move_interface','test_move_ports','test_preview_progress','test_remove_goto_from', ...
    'test_remove_signal','test_split_bus_by_destinations','test_split_bus_selector','test_split_subsystem_parallel'};
[~,id]=fileparts(runDir); watch=['snj_release_' id(end-11:end)];
h=new_system(watch,'Model','ErrorIfShadowed'); guard=onCleanup(@()close_system(h,0));
add_block('built-in/Constant',[watch '/Original'],'Value','41');
[s0,g0]=simunanju.layout.diagramSignature(watch); rows=struct([]);
for k=1:numel(names)
    t=tic; row=struct('test',names{k},'ok',false,'seconds',0,'message','','identifier','','stack',[]);
    try
        if strcmp(names{k},'test_complex_ports')
            [model,~]=make_complex_fixture(runDir,24); file=get_param(model,'FileName'); close_system(model,0);
            test_complex_ports(file);
        else
            feval(names{k});
        end
        row.ok=true;
    catch err
        row.message=err.message; row.identifier=err.identifier;row.stack=err.stack;
        fprintf(2,'%s\n',getReport(err,'extended','hyperlinks','off'));
    end
    row.seconds=toc(t); rows=[rows;row]; %#ok<AGROW>
    fprintf('RELEASE %s: %d (%.1fs)\n',row.test,row.ok,row.seconds);
    [s,g]=simunanju.layout.diagramSignature(watch);
    assert(isequaln(s,s0) && isequaln(g,g0) && get_param(watch,'Handle')==h && ...
        strcmp(get_param(h,'Dirty'),'on') && isempty(get_param(h,'FileName')),'Unrelated diagram changed.');
    record(rows,k==numel(names));
end
fprintf('RELEASE CHECKS %d/%d passed\n',nnz([rows.ok]),numel(rows));
assert(all([rows.ok]),'simunanju:test:Release','Failed: %s',strjoin({rows(~[rows.ok]).test},', '));
end
