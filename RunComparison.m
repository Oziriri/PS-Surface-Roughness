function RunComparison(directory, objectNames, labels, targetRows, centerCropRatio)
% =========================================================================
% RunComparison.m : 복수 시편 비교 분석 스크립트
%
% [역할]
%   여러 시편에 대해 Stereo()를 순서대로 실행하고
%   결과를 나란히 비교하는 Figure와 CSV를 자동 생성
%
%   RunAll.m(업로드 코드)의 비교 분석 기능을 우리 파이프라인에 맞게 재구현
%   - Stereo() 출력: raResult 구조체 (Group A/B/C/D 지표 포함)
%   - Fig 20: 입력 이미지 + 분석 행 나란히 비교
%   - Fig 21: Normal 프로파일 비교
%   - Fig 22: Albedo 프로파일 비교
%   - Fig 23: 편차 프로파일 비교 (Group B 핵심)
%   - Fig 24: Ra 지표 Bar chart 비교 (논문용)
%   - surface_metrics_comparison.csv 저장
%
% 사용법:
%   % 기본 (circle vs scratched_circle)
%   RunComparison('DataSet', {'circle','scratched_circle'}, {'정상','스크래치'})
%
%   % row 직접 지정
%   RunComparison('DataSet', {'circle','scratched_circle'}, {'정상','스크래치'}, [920, 967])
%
%   % 중앙 20%만 분석
%   RunComparison('DataSet', {'circle','scratched_circle'}, {'정상','스크래치'}, [920,967], 0.2)
%
%   % row 자동 + 중앙 30%
%   RunComparison('DataSet', {'circle','scratched_circle'}, {'정상','스크래치'}, 0, 0.3)
%
% 입력:
%   directory        : 데이터 폴더 경로
%   objectNames      : 시편 폴더명 cell array
%   labels           : 시편 표시 이름 cell array (그래프 범례용)
%   targetRows       : 각 시편의 분석 행 (0이면 자동, 생략 가능)
%   centerCropRatio  : 유효 픽셀 구간 중 중앙 비율 (0~1, 기본 1.0=전체)
%                      예) 0.2 → 중앙 20%만 분석
% =========================================================================

    %% 기본값
    if nargin < 1, directory        = 'DataSet'; end
    if nargin < 2, objectNames      = {'circle','scratched_circle'}; end
    if nargin < 3, labels           = objectNames; end
    if nargin < 4, targetRows       = zeros(1, numel(objectNames)); end
    if nargin < 5 || centerCropRatio <= 0 || centerCropRatio > 1
        centerCropRatio = 1.0;
    end

    if ischar(objectNames), objectNames = {objectNames}; end
    if ischar(labels),      labels      = {labels};      end

    numObj   = numel(objectNames);
    colorMat = [0.20 0.40 0.80;   % 파랑
                0.85 0.20 0.20;   % 빨강
                0.10 0.65 0.30;   % 초록
                0.80 0.50 0.10;   % 주황
                0.60 0.20 0.70];  % 보라
    colorMat = colorMat(1:min(numObj, size(colorMat,1)), :);

    fprintf('========================================\n');
    fprintf(' RunComparison: %d개 시편 비교\n', numObj);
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

    %% 비교 결과 저장 폴더
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    if centerCropRatio < 1.0
        outDir = fullfile('results', sprintf('%s_comparison_crop%02d', ...
                 timestamp, round(centerCropRatio*100)));
    else
        outDir = fullfile('results', sprintf('%s_comparison', timestamp));
    end
    mkdir(outDir);
    fprintf('\n[비교 분석] 저장 폴더: %s\n', outDir);

    validIdx = find(~cellfun(@isempty, results));
    if isempty(validIdx)
        fprintf('[오류] 처리된 시편 없음.\n');
        return;
    end

    %% 2. Fig 20: 입력 이미지 + 분석 행 비교 (RunAll Fig 20 스타일)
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

    %% 3. Fig 21: Normal 프로파일 (행=시편, 열=Nx/Ny/Nz) ─────────────────
    % 각 시편을 한 행에, Nx/Ny/Nz를 각 열에 배치
    % → 시편별 법선 패턴 차이를 직접 비교 가능
    try
        fig21 = figure(21); clf;
        set(fig21, 'Name','21. Normal Profile Grid','Color','w');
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
                if isfield(r,'plotXLim'), xlim(r.plotXLim); else, xlim([1,r.ncols]); end
                ylim(yLims{c});
                if k == 1, title(colTitles{c}, 'FontSize', 11); end
                % Ra 수치 표시
                if c == 1
                    text(0.03, 0.88, sprintf('Ra_{Nx}=%.4f', r.Ra_Nx), ...
                         'Units','normalized','FontSize',8,'Color',colorMat(min(k,size(colorMat,1)),:));
                end
            end
        end
        sgtitle('Surface Normal Profile 비교 (행=시편, 열=성분)', 'FontSize',13);
        saveas(fig21, fullfile(outDir, 'Fig21_Normal_Grid.png'));
    catch ME
        fprintf('[경고] Fig21 실패: %s\n', ME.message);
    end

    %% 4. Fig 22: Albedo (행=시편, 열=Profile/분포) ───────────────────────
    try
        fig22 = figure(22); clf;
        set(fig22, 'Name','22. Albedo Grid','Color','w');
        set(fig22, 'Position',[50 50 1000 300*numObj]);

        for k = 1:numObj
            % 왼쪽: Albedo Profile
            subplot(numObj, 2, (k-1)*2 + 1);
            if isempty(results{k})
                axis off; continue;
            end
            r   = results{k};
            xAx = 1:r.ncols;
            plot(xAx, r.profileAlbedo, 'Color', colorMat(min(k,size(colorMat,1)),:), ...
                 'LineWidth', 1.2);
            grid on;
            ylabel(labels{k}, 'FontSize', 10);
            xlabel('Column (px)');
            ylim([0, 1.1]);
            if isfield(r,'plotXLim'), xlim(r.plotXLim); else, xlim([1,r.ncols]); end
            if k == 1, title('Albedo Profile', 'FontSize',11); end
            text(0.03, 0.12, sprintf('mean=%.3f\nstd=%.3f', r.Ra_dev_albedo+mean(r.profileAlbedo(r.rowMask)), ...
                 std(r.profileAlbedo(r.rowMask))), ...
                 'Units','normalized','FontSize',8,'Color',colorMat(min(k,size(colorMat,1)),:));

            % 오른쪽: 분포 히스토그램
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

    %% 5. Fig 23: 논문 핵심 그림 (교수님 피드백 반영 버전) ─────────────────
    % [교수님 피드백]
    %   "그래프가 너무 노이지하게 보인다"
    %   "리플이 천천히 변하는 그래프가 더 나을 것 같다"
    %   "데이터 수를 줄여서 편차가 생기는 정도를 인지할 수 있는 형상으로"
    %   "두 시편(정상/스크래치)을 같이 보이게"
    %
    % [구현 방법]
    %   1. 이동평균(movmean): 픽셀마다 찍지 않고 window 크기로 묶어 평균
    %      → 노이즈성 진동 제거, 전체 추세 유지
    %   2. 원본 데이터를 매우 얇고 반투명하게 뒤에 깔기
    %      → 독자가 "실제 데이터는 이렇고 부드럽게 표현한 거구나" 인지
    %   3. Ra_dev 평균 수평선 표시
    %      → 두 시편의 평균 레벨 차이를 점선으로 명확히 비교
    %
    % [레이아웃]
    %   행=시편 (Input 이미지 개별)
    %   열1: Input + 분석 행   열2: Albedo 비교   열3: 편차(거칠기) 비교
    %   열 2,3은 모든 시편을 한 그래프에 겹쳐서 → 차이를 한눈에 파악

    % 이동평균 window 크기
    % 유효 픽셀의 약 3~5% 권장. 클수록 부드럽지만 국소 패턴 뭉개짐.
    SMOOTH_WINDOW = 40;

    try
        fig23 = figure(23); clf;
        set(fig23, 'Name','23. Paper Figure (Smoothed)','Color','w');
        set(fig23, 'Position',[50 50 1400 350*numObj]);

        % ── 데이터 전처리: 이동평균 적용 ────────────────────────────────
        albSmooth = cell(numObj, 1);
        devSmooth = cell(numObj, 1);
        devAlbSmooth = cell(numObj, 1);
        vcAll     = cell(numObj, 1);

        for k = validIdx(:)'
            r    = results{k};
            vc   = r.validCols;
            vNx  = r.profileNx(r.rowMask);
            vAlb = r.profileAlbedo(r.rowMask);

            vcAll{k} = vc;

            if ~isempty(vNx)
                devNx_k      = abs(vNx - mean(vNx));
                devSmooth{k} = movmean(devNx_k, SMOOTH_WINDOW);
            end
            if ~isempty(vAlb)
                albSmooth{k}    = movmean(vAlb, SMOOTH_WINDOW);
                devAlb_k        = abs(vAlb - mean(vAlb));
                devAlbSmooth{k} = movmean(devAlb_k, SMOOTH_WINDOW);
            end
        end

        % ── subplot 그리기 (행=시편, 각 행에 독립 그래프) ─────────────────
        % 기존: 열2/열3에 모든 시편을 겹쳐서 그림 → 분리되지 않아 혼란
        % 수정: 각 시편의 행에 자기 자신의 그래프만 그림 (완전 분리)
        %        단, 이동평균으로 부드럽게 + Ra_dev 수평선으로 수준 표시
        for k = 1:numObj
            color_k = colorMat(min(k, size(colorMat,1)), :);
            r = results{k};

            % ─── 열 1: 입력 이미지 + 분석 행 ────────────────────────────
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
                catch
                    axis off;
                end
            else
                axis off;
            end
            ylabel(labels{k}, 'FontSize',12, 'FontWeight','bold');
            if k == 1, title('Input', 'FontSize',11); end

            % ─── 열 2: Albedo Profile (시편별 독립, 이동평균 적용) ────────
            % 원본(반투명 얇은선) + 이동평균(굵은선) + 평균 수평선
            subplot(numObj, 3, (k-1)*3 + 2);
            if ~isempty(r) && ~isempty(albSmooth{k})
                vc   = vcAll{k};
                vAlb = r.profileAlbedo(r.rowMask);
                hold on;
                % 원본 데이터: 반투명 얇은선 (실제 데이터 참고용)
                %plot(vc, vAlb, 'Color',[color_k, 0.15], 'LineWidth',0.5);
                % 이동평균: 굵고 선명한 주 곡선
                plot(vc, albSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                % 평균 수평선
                alb_mean = mean(vAlb);
                yline(alb_mean, '--', sprintf('mean=%.3f', alb_mean), ...
                      'Color',color_k, 'LineWidth',1.2, 'FontSize',9, ...
                      'LabelHorizontalAlignment','left');
                hold off;
                grid on;
                xlabel('Column (px)'); ylabel('Albedo');
                ylim([0, 1.1]);
                if isfield(r,'plotXLim'), xlim(r.plotXLim); end
                title(sprintf('Albedo  std=%.3f', std(vAlb)), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                % 첫 행에만 열 제목 추가
                t = title(sprintf('Albedo Profile (window=%d)', SMOOTH_WINDOW), 'FontSize',10);
            end

            % ─── 열 3: 편차 Profile (시편별 독립, 이동평균 적용) ──────────
            % 원본(반투명) + 이동평균(굵은선) + Ra_dev 수평선
            % Ra_dev 수평선의 높이가 시편마다 다름 → 행별 비교로 차이 인지
            subplot(numObj, 3, (k-1)*3 + 3);
            if ~isempty(r) && ~isempty(devSmooth{k})
                vc      = vcAll{k};
                vNx_k   = r.profileNx(r.rowMask);
                devNx_k = abs(vNx_k - mean(vNx_k));
                hold on;
                % 원본 데이터: 반투명 얇은선
                %plot(vc, devNx_k, 'Color',[color_k, 0.12], 'LineWidth',0.5);
                % 이동평균: 굵고 선명한 주 곡선
                plot(vc, devSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                % Ra_dev 수평선: 이 시편의 평균 편차 수준
                yline(r.Ra_dev_Nx, '--', ...
                      sprintf('Ra_{dev}=%.4f', r.Ra_dev_Nx), ...
                      'Color',color_k, 'LineWidth',1.5, 'FontSize',9, ...
                      'LabelHorizontalAlignment','right');
                hold off;
                grid on;
                xlabel('Column (px)'); ylabel('|Nx - mean(Nx)|');
                if isfield(r,'plotXLim'), xlim(r.plotXLim); end
                title(sprintf('Deviation  Ra_{dev}=%.4f', r.Ra_dev_Nx), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                title(sprintf('Deviation Profile (Group B, w=%d)', SMOOTH_WINDOW), 'FontSize',10);
            end
        end

        sgtitle('Paper Figure: Input / Albedo / Deviation Profile (각 행 = 독립 시편)', ...
                'FontSize',13, 'FontWeight','bold');
        saveas(fig23, fullfile(outDir, 'Fig23_Paper_Smoothed.png'));
    catch ME
        fprintf('[경고] Fig23 실패: %s\n', ME.message);
    end

    %% 6. Fig 24: Ra Bar chart 비교 (논문용)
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
            xticks(1:numObj);
            xticklabels(labels);
            xtickangle(20);
            title(dispNames{m}, 'Interpreter','tex', 'FontSize',9);
            grid on;
        end
        sgtitle('Ra 지표 비교 (Bar Chart) — [B] 그룹이 스크래치 감지 핵심', 'FontSize',11);
        saveas(fig24, fullfile(outDir, 'Fig24_Ra_Bar_Comparison.png'));
    catch ME
        fprintf('[경고] Fig24 실패: %s\n', ME.message);
    end

    %% 7. CSV 저장 (논문 표 작성용)
    try
        fid = fopen(fullfile(outDir, 'surface_metrics_comparison.csv'), 'w');
        % 헤더
        fprintf(fid, 'Object,Row,');
        fprintf(fid, 'Ra_Nx[A],Ra_Ny[A],Ra_angle[A],Ra_albedo_hf[A],');
        fprintf(fid, 'Ra_dev_Nx[B],Ra_dev_Ny[B],Ra_dev_combined[B],Ra_dev_albedo[B],');
        fprintf(fid, 'Ra_Nx_nz[C],Ra_dev_Nx_nz[C],Ra_dev_alb_nz[C],');
        fprintf(fid, 'Ra_lowfreq[D],Ra_highfreq[D]\n');
        % 데이터
        for k = 1:numObj
            if isempty(results{k})
                fprintf(fid, '%s,FAILED\n', objectNames{k});
                continue;
            end
            r = results{k};
            fprintf(fid, '%s,%d,', r.objectName, r.targetRow);
            fprintf(fid, '%.6f,%.6f,%.4f,%.6f,', r.Ra_Nx, r.Ra_Ny, r.Ra_angle, r.Ra_albedo_hf);
            fprintf(fid, '%.6f,%.6f,%.6f,%.6f,', r.Ra_dev_Nx, r.Ra_dev_Ny, r.Ra_dev_combined, r.Ra_dev_albedo);
            fprintf(fid, '%.6f,%.6f,%.6f,', r.Ra_Nx_nz, r.Ra_dev_Nx_nz, r.Ra_dev_alb_nz);
            fprintf(fid, '%.6f,%.6f\n', r.Ra_lowfreq, r.Ra_highfreq);
        end
        fclose(fid);
        fprintf('   CSV 저장: surface_metrics_comparison.csv\n');
    catch ME
        fprintf('[경고] CSV 저장 실패: %s\n', ME.message);
    end

    fprintf('\n>> RunComparison 완료! → %s\n', outDir);
    fprintf('========================================\n');
end

%% ── 내부 helper ──────────────────────────────────────────────────────────
function xlim_auto(results, validIdx, field)
% 유효 시편들 중 최대 ncols를 기준으로 xlim 설정
    maxN = 0;
    for k = validIdx(:)'
        if ~isempty(results{k}) && isfield(results{k}, field)
            maxN = max(maxN, results{k}.(field));
        end
    end
    if maxN > 0
        xlim([1, maxN]);
    end
end