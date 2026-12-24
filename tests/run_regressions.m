function results = run_regressions(outDir,subset)
%RUN_REGRESSIONS Run all regressions, or a string array of exact test names.
% Use an isolated R2023b -batch process for the full suite.
arguments
    outDir (1,1) string = string(fullfile(tempdir,'SimuNanjuRegressions'))
    subset string = "all"
end
tests = fileparts(mfilename('fullpath')); root = fileparts(tests);
oldPath = path; restorePath = onCleanup(@() path(oldPath)); %#ok<NASGU>
oldRng = rng; restoreRng = onCleanup(@() rng(oldRng)); %#ok<NASGU>
addpath(root,tests,fullfile(tests,'helpers'));
names = { 'test_metric_gate'; 'test_line_conflict_report'; 'test_beam_route_search'; 'test_unmeasured_metrics_gate'; ...
    'test_port_grid_rows'; 'test_control_graph'; 'test_generic_refinements'; 'test_rebuild_fanout_trees'; 'test_compact_outer_lanes'; ...
    'test_more_backend'; ...
    'test_more_pareto'; 'test_more_compare_contract'; 'test_general_models'; 'test_holdout_models'; 'test_layout_modes_r2023b'; ...
    'test_incremental_refine'; 'test_layout_style'; 'test_oriented_layout'; ...
    'test_channel_lanes'; 'test_fan_trunks'; 'test_layout_heights'; ...
    'test_layout_preferences'; 'test_selection_contract'; 'test_refine_layout'; ...
    'test_menu_stack'; 'test_auto_connect'; 'test_rename_forward'; ...
    'test_goto_chain'; 'test_move_blocks'; 'test_bus_line_element'; ...
    'test_create_subsystem'; 'test_break_subsystem'; 'test_merge_subsystems'; ...
    'test_stateflow_signature'; 'test_comparison_and_labels'; 'test_wide_interface'; ...
    'test_orientation_normalize'; 'test_bus_element_remove'; 'test_row_feasibility'; ...
    'test_dirty_diagram_preview'; 'test_dirty_linked_preview'; 'test_linked_block_layout'; ...
    'test_sift_order'; 'test_port_chain_order'; 'test_crossing_order_policy'; ...
    'test_feedback_lanes'; 'test_feedback_routing'; 'test_comment_follow'; 'test_edge_topologies'; ...
    'test_apply_geometry'; 'test_terminal_polish'; 'test_two_sided_fans'; ...
    'test_virtual_links'; 'test_virtual_flow'; 'test_quiet_channels'; 'test_joint_terminals'; ...
    'test_pin_repair'; 'test_complete_layout' };
if ~isequal(subset,"all")
    assert(~isempty(subset) && all(ismember(subset(:),names)),'Unknown or empty test selection.');
    names = cellstr(unique(subset(:),'stable'));
end
if any(strcmp(names,'test_stateflow_signature')) && ~batchStartupOptionUsed
    error('simunanju:test:BatchRequired','Run the Stateflow regression in an isolated R2023b -batch process.');
end
% This is the 24-channel SOURCE corresponding to the two accepted comparison
% previews, not a preview and not an output directory.
fixture = fullfile(root,'artifacts','r2023b','tpffb85edd_b61c_4ac3_8b1f_26f90627405c','snj_replay_f90627405c.slx');
[record,runDir] = startTestEvidence(outDir,'regressions');
results = struct('test',{},'ok',{},'seconds',{},'message',{},'status',{},'identifier',{},'stack',{});
for k = 1:numel(names)
    nm = names{k}; t = tic; status = 'ok'; msg = ''; id = ''; stack = [];
    try
        switch nm
            case {'test_oriented_layout','test_selection_contract','test_wide_interface','test_comparison_and_labels'}
                if ~isfile(fixture)
                    % A clean release archive has no local artifacts. Generate
                    % the real 24-channel source instead of skipping four tests.
                    [model,~]=make_complex_fixture(runDir,24);
                    fixture=get_param(model,'FileName');close_system(model,0);
                end
                if strcmp(nm,'test_oriented_layout')
                    feval(nm,fixture,runDir);
                else
                    feval(nm,fixture);
                end
            case 'test_general_models'
                rows = test_general_models(outDir);
                if all([rows.skipped]), status = 'skip'; msg = 'All model cases skipped; see general_models.json.'; end
            case 'test_layout_heights'
                test_layout_heights(runDir);
            case 'test_stateflow_signature'
                if isfile(fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos','slrgex_stt_boiler.slx'))
                    test_stateflow_signature();
                else
                    status = 'skip'; msg = 'Stateflow demo model not installed.';
                end
            otherwise
                % Includes channel_lanes() (24 channels) and layout_preferences()
                % (default mode; never opt in to writing real preferences).
                feval(nm);
        end
    catch ME
        status = 'error'; msg = ME.message; id = ME.identifier; stack = ME.stack;
    end
    s = toc(t); ok = strcmp(status,'ok');
    results(end+1) = struct('test',nm,'ok',ok,'seconds',s,'message',msg, ...
        'status',status,'identifier',id,'stack',stack); %#ok<AGROW>
    fprintf('%-5s %-32s %6.1fs  %s\n',upper(status),nm,s,msg);
    record(results,k==numel(names));
end
fprintf('\n%d/%d passed, %d skipped, %d errors\n',nnz([results.ok]),numel(results), ...
    nnz(strcmp({results.status},'skip')),nnz(strcmp({results.status},'error')));
end
