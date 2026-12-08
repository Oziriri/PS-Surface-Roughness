function RunComparison_CommonXLim(directory, objectNames, labels, targetRows, centerCropRatio)
% =========================================================================
% RunComparison_CommonXLim.m : 복수 시편 비교 — 방법 2: 공통 절대 X축
%
% [X축 통일 방식]
%   모든 시편의 크롭 구간(plotXLim)을 합집합하여 공통 범위를 계산하고
%   모든 그래프에 동일한 절대 픽셀 좌표 범위(commonXLim)를 적용.
%
%   장점: 구현 단순, 절대 픽셀 위치 그대로 유지
%   단점: 물체 위치가 많이 다르면 빈 공간(NaN 구간)이 생길 수 있음
%
% 사용법:
%   RunComparison_CommonXLim('DataSet', {'circle','scratched_circle','rough'}, ...
%                            {'정상','스크래치','거침'}, 0, 0.3)
%
% 입력:
%   directory        : 데이터 폴더 경로
%   objectNames      : 시편 폴더명 cell array
%   labels           : 시편 표시 이름 cell array
%   targetRows       : 분석 행 (0이면 자동)
%   centerCropRatio  : 중앙 크롭 비율 (0~1, 기본 1.0=전체)
% =========================================================================

    %% 기본값
    if nargin < 1, directory       = 'DataSet'; end
    if nargin < 2, objectNames     = {'circle','scratched_circle'}; end
    if nargin < 3, labels          = objectNames; end
    if nargin < 4, targetRows      = zeros(1, numel(objectNames)); end
    if nargin < 5 || centerCropRatio <= 0 || centerCropRatio > 1
        centerCropRatio = 1.0;
    end

    if ischar(objectNames), objectNames = {objectNames}; end
    if ischar(labels),      labels      = {labels};      end

    numObj   = numel(objectNames);
    colorMat = [0.20 0.40 0.80;
                0.85 0.20 0.20;
                0.10 0.65 0.30;
                0.80 0.50 0.10;
                0.60 0.20 0.70];
    colorMat = colorMat(1:min(numObj, size(colorMat,1)), :);

    fprintf('========================================\n');
    fprintf(' RunComparison_CommonXLim: %d개 시편 비교\n', numObj);
    fprintf(' X축 방식: 공통 절대 픽셀 범위 (합집합)\n');
    if centerCropRatio < 1.0
        fprintf(' 중앙 크롭: %.0f%% 적용\n', centerCropRatio*100);
    end
    fprintf('========================================\n\n');

    %% 1. 각 시편 Stereo() 실행
    results = cell(numObj, 1);
    status  = strings(numObj, 1);

    for k = 1:numObj
        fprintf('\n[%d/%d] %s 처리 중...\n', k, numObj, objectNames{k});
        fprintf('----------------------------------------\n');
        try
            if targetRows(min(k,end)) == 0
                results{k} = Stereo(directory, objectNames{k}, 8, 8, 0, centerCropRatio);
            else
                results{k} = Stereo(directory, objectNames{k}, 8, 8, targetRows(min(k,end)), centerCropRatio);
            end
            status(k) = "OK";
        catch ME
            fprintf('[경고] %s 실패: %s\n', objectNames{k}, ME.message);
            results{k} = [];
            status(k)  = "FAILED";
        end
    end

    %% 저장 폴더
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    if centerCropRatio < 1.0
        outDir = fullfile('results', sprintf('%s_commonXLim_crop%02d', ...
                 timestamp, round(centerCropRatio*100)));
    else
        outDir = fullfile('results', sprintf('%s_commonXLim', timestamp));
    end
    mkdir(outDir);
    fprintf('\n[비교 분석] 저장 폴더: %s\n', outDir);

    validIdx = find(~cellfun(@isempty, results));
    if isempty(validIdx)
        fprintf('[오류] 처리된 시편 없음.\n');
        return;
    end

    %% ── [핵심] 공통 X축 범위 계산 ──────────────────────────────────────
    % 모든 유효 시편의 plotXLim 합집합
    % → 어떤 시편의 데이터도 잘리지 않는 최소한의 공통 범위
    allXmin = min(cellfun(@(r) r.plotXLim(1), results(validIdx)));
    allXmax = max(cellfun(@(r) r.plotXLim(2), results(validIdx)));
    commonXLim = [allXmin, allXmax];

    fprintf('[공통 X축] col %d ~ %d px (전 시편 합집합)\n\n', allXmin, allXmax);

    %% 2. Fig 20: 입력 이미지 + 분석 행
    try
        fig20 = figure(20); clf;
        set(fig20, 'Name','20. Input Images Comparison','Color','w');
        for k = 1:numObj
            subplot(1, numObj, k);
            if isempty(results{k}), axis off; title(labels{k}); continue; end
            r   = results{k};
            img = imread(sprintf('%s/%s/%s.%d.bmp', ...
                         directory, r.objectName, r.objectName, 0));
            if size(img,3)==3, img=img(:,:,1); end
            imshow(img, []);
            hold on;
            line([1,r.ncols],[r.targetRow,r.targetRow],'Color','r','LineWidth',2);
            hold off;
            title(sprintf('%s\nrow=%d', labels{k}, r.targetRow), 'FontSize',10);
        end
        sgtitle('Input Image + 분석 Row 비교', 'FontSize',12);
        saveas(fig20, fullfile(outDir, 'Fig20_Input_Comparison.png'));
    catch ME
        fprintf('[경고] Fig20 실패: %s\n', ME.message);
    end

    %% 3. Fig 21: Normal 프로파일 — 공통 X축 적용
    try
        fig21 = figure(21); clf;
        set(fig21, 'Name','21. Normal Profile Grid [공통 X축]','Color','w');
        set(fig21, 'Position',[50 50 1400 300*numObj]);

        profileFields = {'profileNx','profileNy','profileNz'};
        colTitles     = {'Nx Profile','Ny Profile','Nz Profile'};
        yLabels       = {'Nx','Ny','Nz'};
        yLines        = {0, 0, 0.8};
        yLims         = {[-1.1,1.1], [-1.1,1.1], [0,1.1]};

        for k = 1:numObj
            for c = 1:3
                subplot(numObj, 3, (k-1)*3 + c);
                if isempty(results{k})
                    axis off;
                    if k==1, title(colTitles{c}); end
                    continue;
                end
                r    = results{k};
                xAx  = 1:r.ncols;
                yVec = r.(profileFields{c});
                plot(xAx, yVec, 'Color', colorMat(min(k,size(colorMat,1)),:), ...
                     'LineWidth', 1.2);
                yline(yLines{c}, 'k--', 'LineWidth', 0.8);
                grid on;
                ylabel(sprintf('%s\n%s', labels{k}, yLabels{c}), 'FontSize', 9);
                xlabel('Column (px)');
                xlim(commonXLim);   % ← 공통 범위 적용
                ylim(yLims{c});
                if k == 1, title(colTitles{c}, 'FontSize', 11); end
                if c == 1
                    text(0.03, 0.88, sprintf('Ra_{Nx}=%.4f', r.Ra_Nx), ...
                         'Units','normalized','FontSize',8, ...
                         'Color',colorMat(min(k,size(colorMat,1)),:));
                end
            end
        end
        sgtitle(sprintf('Surface Normal Profile 비교 [공통 X축: col %d~%d]', ...
                allXmin, allXmax), 'FontSize',13);
        saveas(fig21, fullfile(outDir, 'Fig21_Normal_Grid.png'));
    catch ME
        fprintf('[경고] Fig21 실패: %s\n', ME.message);
    end

    %% 4. Fig 22: Albedo — 공통 X축 적용
    try
        fig22 = figure(22); clf;
        set(fig22, 'Name','22. Albedo Grid [공통 X축]','Color','w');
        set(fig22, 'Position',[50 50 1000 300*numObj]);

        for k = 1:numObj
            subplot(numObj, 2, (k-1)*2 + 1);
            if isempty(results{k}), axis off; continue; end
            r   = results{k};
            xAx = 1:r.ncols;
            plot(xAx, r.profileAlbedo, 'Color', colorMat(min(k,size(colorMat,1)),:), ...
                 'LineWidth', 1.2);
            grid on;
            ylabel(labels{k}, 'FontSize', 10);
            xlabel('Column (px)');
            ylim([0, 1.1]);
            xlim(commonXLim);   % ← 공통 범위 적용
            if k == 1, title('Albedo Profile', 'FontSize',11); end
            text(0.03, 0.12, sprintf('mean=%.3f\nstd=%.3f', ...
                 mean(r.profileAlbedo(r.rowMask)), std(r.profileAlbedo(r.rowMask))), ...
                 'Units','normalized','FontSize',8,'Color',colorMat(min(k,size(colorMat,1)),:));

            subplot(numObj, 2, (k-1)*2 + 2);
            validAlb = r.profileAlbedo(r.rowMask);
            if ~isempty(validAlb)
                histogram(validAlb, 30, 'FaceColor', colorMat(min(k,size(colorMat,1)),:), ...
                          'FaceAlpha', 0.6, 'EdgeColor','none');
            end
            grid on;
            xlabel('Albedo'); ylabel('Pixel Count');
            xlim([0,1]);
            if k == 1, title('Albedo 분포 (균일할수록 고름)', 'FontSize',11); end
        end
        sgtitle('Albedo 비교 (행=시편)', 'FontSize',13);
        saveas(fig22, fullfile(outDir, 'Fig22_Albedo_Grid.png'));
    catch ME
        fprintf('[경고] Fig22 실패: %s\n', ME.message);
    end

    %% 5. Fig 23: Paper Figure — 공통 X축 적용
    SMOOTH_WINDOW = 40;
    try
        fig23 = figure(23); clf;
        set(fig23, 'Name','23. Paper Figure [공통 X축]','Color','w');
        set(fig23, 'Position',[50 50 1400 350*numObj]);

        albSmooth    = cell(numObj, 1);
        devSmooth    = cell(numObj, 1);
        vcAll        = cell(numObj, 1);

        for k = validIdx(:)'
            r    = results{k};
            vc   = r.validCols;
            vNx  = r.profileNx(r.rowMask);
            vAlb = r.profileAlbedo(r.rowMask);
            vcAll{k} = vc;
            if ~isempty(vNx)
                devSmooth{k} = movmean(abs(vNx - mean(vNx)), SMOOTH_WINDOW);
            end
            if ~isempty(vAlb)
                albSmooth{k} = movmean(vAlb, SMOOTH_WINDOW);
            end
        end

        for k = 1:numObj
            color_k = colorMat(min(k, size(colorMat,1)), :);
            r = results{k};

            % 열 1: 입력 이미지
            subplot(numObj, 3, (k-1)*3 + 1);
            if ~isempty(r)
                try
                    img = imread(sprintf('%s/%s/%s.%d.bmp', ...
                                 directory, r.objectName, r.objectName, 0));
                    if size(img,3)==3, img=img(:,:,1); end
                    imshow(img, []);
                    hold on;
                    line([1,size(img,2)],[r.targetRow,r.targetRow], ...
                         'Color','r','LineWidth',2);
                    hold off;
                catch, axis off;
                end
            else
                axis off;
            end
            ylabel(labels{k}, 'FontSize',12, 'FontWeight','bold');
            if k == 1, title('Input', 'FontSize',11); end

            % 열 2: Albedo — 공통 X축
            subplot(numObj, 3, (k-1)*3 + 2);
            if ~isempty(r) && ~isempty(albSmooth{k})
                vc   = vcAll{k};
                vAlb = r.profileAlbedo(r.rowMask);
                hold on;
                plot(vc, albSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                alb_mean = mean(vAlb);
                yline(alb_mean, '--', sprintf('mean=%.3f', alb_mean), ...
                      'Color',color_k, 'LineWidth',1.2, 'FontSize',9, ...
                      'LabelHorizontalAlignment','left');
                hold off;
                grid on;
                xlabel('Column (px)'); ylabel('Albedo');
                ylim([0, 1.1]);
                xlim(commonXLim);   % ← 공통 범위 적용
                title(sprintf('Albedo  std=%.3f', std(vAlb)), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                title(sprintf('Albedo Profile (window=%d) [공통 X축]', SMOOTH_WINDOW), 'FontSize',10);
            end

            % 열 3: Deviation — 공통 X축
            subplot(numObj, 3, (k-1)*3 + 3);
            if ~isempty(r) && ~isempty(devSmooth{k})
                vc = vcAll{k};
                hold on;
                plot(vc, devSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                yline(r.Ra_dev_Nx, '--', ...
                      sprintf('Ra_{dev}=%.4f', r.Ra_dev_Nx), ...
                      'Color',color_k, 'LineWidth',1.5, 'FontSize',9, ...
                      'LabelHorizontalAlignment','right');
                hold off;
                grid on;
                xlabel('Column (px)'); ylabel('|Nx - mean(Nx)|');
                xlim(commonXLim);   % ← 공통 범위 적용
                title(sprintf('Deviation  Ra_{dev}=%.4f', r.Ra_dev_Nx), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                title(sprintf('Deviation Profile (Group B, w=%d) [공통 X축]', ...
                      SMOOTH_WINDOW), 'FontSize',10);
            end
        end

        sgtitle(sprintf('Paper Figure [공통 X축: col %d~%d]', allXmin, allXmax), ...
                'FontSize',13, 'FontWeight','bold');
        saveas(fig23, fullfile(outDir, 'Fig23_Paper_Smoothed.png'));
    catch ME
        fprintf('[경고] Fig23 실패: %s\n', ME.message);
    end

    %% 6. Fig 24: Ra Bar chart
    try
        fig24 = figure(24); clf;
        set(fig24, 'Name','24. Ra Bar Chart Comparison','Color','w');

        metricFields = {'Ra_Nx','Ra_albedo_hf','Ra_dev_Nx','Ra_dev_Ny', ...
                        'Ra_dev_combined','Ra_dev_albedo','Ra_Nx_nz','Ra_dev_Nx_nz'};
        dispNames    = {'Ra_{Nx}[A]','Ra_{alb,hf}[A]','Ra_{dev,Nx}[B]','Ra_{dev,Ny}[B]', ...
                        'Ra_{dev,comb}[B]','Ra_{dev,alb}[B]','Ra_{Nx,nz}[C]','Ra_{dev,nz}[C]'};

        vals = NaN(numObj, numel(metricFields));
        for k = 1:numObj
            if isempty(results{k}), continue; end
            for m = 1:numel(metricFields)
                if isfield(results{k}, metricFields{m})
                    vals(k,m) = results{k}.(metricFields{m});
                end
            end
        end

        numMetrics = numel(metricFields);
        for m = 1:numMetrics
            subplot(2, ceil(numMetrics/2), m);
            b = bar(vals(:,m), 'FaceColor','flat');
            for k = 1:numObj
                b.CData(k,:) = colorMat(min(k,size(colorMat,1)),:);
            end
            xticks(1:numObj); xticklabels(labels); xtickangle(20);
            title(dispNames{m}, 'Interpreter','tex', 'FontSize',9);
            grid on;
        end
        sgtitle('Ra 지표 비교 (Bar Chart) — [B] 그룹이 스크래치 감지 핵심', 'FontSize',11);
        saveas(fig24, fullfile(outDir, 'Fig24_Ra_Bar_Comparison.png'));
    catch ME
        fprintf('[경고] Fig24 실패: %s\n', ME.message);
    end

    %% 7. CSV 저장
    try
        fid = fopen(fullfile(outDir, 'surface_metrics_comparison.csv'), 'w');
        fprintf(fid, 'Object,Row,');
        fprintf(fid, 'Ra_Nx[A],Ra_Ny[A],Ra_angle[A],Ra_albedo_hf[A],');
        fprintf(fid, 'Ra_dev_Nx[B],Ra_dev_Ny[B],Ra_dev_combined[B],Ra_dev_albedo[B],');
        fprintf(fid, 'Ra_Nx_nz[C],Ra_dev_Nx_nz[C],Ra_dev_alb_nz[C],');
        fprintf(fid, 'Ra_lowfreq[D],Ra_highfreq[D]\n');
        for k = 1:numObj
            if isempty(results{k})
                fprintf(fid, '%s,FAILED\n', objectNames{k}); continue;
            end
            r = results{k};
            fprintf(fid, '%s,%d,', r.objectName, r.targetRow);
            fprintf(fid, '%.6f,%.6f,%.4f,%.6f,', r.Ra_Nx, r.Ra_Ny, r.Ra_angle, r.Ra_albedo_hf);
            fprintf(fid, '%.6f,%.6f,%.6f,%.6f,', r.Ra_dev_Nx, r.Ra_dev_Ny, r.Ra_dev_combined, r.Ra_dev_albedo);
            fprintf(fid, '%.6f,%.6f,%.6f,', r.Ra_Nx_nz, r.Ra_dev_Nx_nz, r.Ra_dev_alb_nz);
            fprintf(fid, '%.6f,%.6f\n', r.Ra_lowfreq, r.Ra_highfreq);
        end
        fclose(fid);
        fprintf('   CSV 저장 완료\n');
    catch ME
        fprintf('[경고] CSV 저장 실패: %s\n', ME.message);
    end

    fprintf('\n>> RunComparison_CommonXLim 완료! → %s\n', outDir);
    fprintf('========================================\n');
end