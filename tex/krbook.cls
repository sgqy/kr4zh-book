\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{krbook}[2026/12/27 《韩语DLC》版式]
% SPDX-License-Identifier: MIT
% 开本 JIS B5，双面排，边栏总在外侧。
% 两种输出：screen 屏幕彩色（默认）、print 印刷彩色（CMYK）。
% 一课一个文件，只写正文，第一行是 \lesson{课号}；整册是 vol1/book.tex 这样的文件。
\def\kr@out{screen}
\DeclareOption{screen}{\def\kr@out{screen}}
\DeclareOption{print}{\def\kr@out{print}}
\ProcessOptions\relax
\LoadClass[10pt,twoside]{article}
\RequirePackage[paperwidth=182mm,paperheight=257mm,inner=20mm,textwidth=108mm,top=22mm,textheight=212mm,headheight=12pt,headsep=6mm,footskip=9mm,nomarginpar]{geometry}
\RequirePackage[no-math]{luatexja-fontspec}
\RequirePackage{xcolor,array,multicol,luamplib}
\newdimen\fullw\fullw=145mm        % 通栏宽：正文栏 + 间隔 + 边栏
\newdimen\krmarginsep\krmarginsep=5mm
\newdimen\krmarginw\krmarginw=32mm
\directlua{krbook = require("krbook")}
\edef\kr@markattr{\directlua{tex.print(krbook.markattr)}}
\edef\kr@fullattr{\directlua{tex.print(krbook.fullattr)}}
\edef\kr@headattr{\directlua{tex.print(krbook.headattr)}}
\directlua{krbook.setup_colors("\kr@out")}
% 前言、索引等没有边栏的页面，正文放宽到通栏；\kr@width 只能在新的一页开头用
\newcommand\kr@width[1]{\global\textwidth#1\relax\global\hsize\textwidth\global\columnwidth\textwidth\global\linewidth\textwidth
  \global\evensidemargin\dimexpr\paperwidth-20mm-\textwidth-1in\relax}

% ---------- 字体 ----------
% 每多一种字号就要多载入一批字体，全书只用 8、9.3、10、10.5、11.5、13、17、23 pt
\directlua{luaotfload.add_fallback("krserif",{"name:NotoSerifCJKkr-Regular:mode=node;script=hang;"})
  luaotfload.add_fallback("krsans",{"name:NotoSansCJKkr-Medium:mode=node;script=hang;"})}
\setmainfont{CharisSIL}[Extension=.ttf,UprightFont=*-Regular,BoldFont=*-Bold,ItalicFont=*-Italic,UprightFeatures={RawFeature={fallback=krserif}},BoldFeatures={RawFeature={fallback=krsans}}]
\setmainjfont{Noto Serif CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Medium},BoldFeatures={JFM=quanjiao}]
\setsansjfont{Noto Sans CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Bold},BoldFeatures={JFM=quanjiao}]
\setsansfont{Noto Sans CJK SC}[BoldFont={Noto Sans CJK SC Bold}]
\setmonofont{Noto Sans Mono CJK SC}
\newjfontfamily\jafont{Noto Serif CJK JP}[JFM=ujis,BoldFont={Noto Sans CJK JP Medium},BoldFeatures={JFM=ujis}]
\newjfontfamily\hanjafont{Noto Serif CJK KR}[JFM=ujis]
\newfontfamily\kofont{Noto Serif CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Medium},BoldFeatures={Script=Hangul,Language=Korean}]
\newfontfamily\kosans{Noto Sans CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Bold},BoldFeatures={Script=Hangul,Language=Korean}]
\ltjsetparameter{jacharrange={-2,-7},xkanjiskip={.2\zw plus 1pt minus .5pt}}
% “1～5”不在波浪线两边换行
\ltjsetparameter{prebreakpenalty={`～,10000},postbreakpenalty={`～,10000}}
% 韩文按西文断行；进入页眉、边栏前要用 \zhsetup 复位，否则会继承韩文设置而缺字
\newcommand\zhsetup{\normalfont\ltjsetparameter{jacharrange={-2,+3,+6,-7,+9}}}
\newcommand\kosetup{\kofont\ltjsetparameter{jacharrange={-3,-6,-7,-9}}}
\newcommand\ko[1]{{\kosetup #1}}
\newcommand\kohead[1]{{\kosetup\kosans\bfseries #1}}
\newcommand\ja[1]{{\jafont #1}}
\newcommand\ipa[1]{{\normalfont\ltjsetparameter{jacharrange={-2,-3,-9}}[#1]}}
\newcommand\ipaof[1]{\ipa{\directlua{tex.sprint(-2,krbook.ipa("\luaescapestring{#1}"))}}}

% ---------- 韩文标记 ----------
% \K{저<는> {대학교|大學校}<에서> [같이=가치] 가<<아서>>}
\protected\def\K#1{{\kosetup\directlua{krbook.K("\luaescapestring{\detokenize{#1}}")}}}
\newdimen\kr@raise\kr@raise=1.0em
\font\krrubylarge="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6.7pt
\font\krrubysmall="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6pt
\newcommand\krcell[2]{\leavevmode\begingroup
  \setbox0\hbox{#1}\setbox2\hbox{{\ifdim\f@size pt>11pt \krrubylarge\else\krrubysmall\fi\color{krhanja}#2}}%
  \hbox to\wd0{\rlap{\raise1.02em\hbox to\wd0{\hss\box2\hss}}\box0}\endgroup}
\newcommand\krgram[1]{\begingroup\directlua{if krbook.level >= 3 then tex.sprint("\\color{krgram}") end}#1\endgroup}
\newcommand\krtarget[1]{\begingroup\directlua{if krbook.level >= 1 then tex.sprint("\\color{krgram}") krbook.newmark("target") end}#1\endgroup}
\newcommand\krsound[3]{\begingroup\directlua{if krbook.level >= 2 then krbook.newmark("sound") end}#1\endgroup
  \directlua{krbook.soundnote("\luaescapestring{\detokenize{#2}}","\luaescapestring{\detokenize{#3}}")}}
\newcommand\krsample[2]{\begingroup\directlua{krbook.newmark("#1")}\ifcsname krsample@#1\endcsname\else\color{krgram}\fi\ko{#2}\endgroup} % 凡例里的样子：gram、target、sound
\expandafter\let\csname krsample@sound\endcsname\relax
\newcommand\krpron[1]{{\color{krsound}\ko{\,[#1]}}}
\newcommand\krword[1]{\ko{#1}}
\newcommand\krhan[1]{{\color{krhanja}\ko{#1}}}
% 韩文正文。hanja: all/first/hard/none，不写就按课号自动定；size/lead 是字号和行距
\ExplSyntaxOn
\keys_define:nn{krbook/text}{
  size.tl_set:N=\l_kr_size_tl, lead.tl_set:N=\l_kr_lead_tl, hanja.tl_set:N=\l_kr_hanja_tl,
  save.tl_set:N=\l_kr_save_tl, save.initial:n={},
  small.meta:n={size=10.5,lead=20}, % 泛读和例题用，比精读小一号
  size.initial:n=11.5, lead.initial:n=24, hanja.initial:n={} }
\NewDocumentEnvironment{krtext}{O{}+b}{
  \par\begingroup\keys_set:nn{krbook/text}{#1}
  \directlua{krbook.saved=krbook.hanja~krbook.hanja=("\l_kr_hanja_tl"):match("\@percentchar a+")~or~krbook.hanja~
    krbook.texts["\l_kr_save_tl"]="\luaescapestring{\detokenize{#2}}"}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax\clubpenalty0\relax % 行距大，段首一行可以留在页尾，免得空出两三行
  \directlua{krbook.K("\luaescapestring{\detokenize{#2}}")}\par
  \directlua{krbook.hanja=krbook.saved}\endgroup}{}
% 课末重读：把前面用 save=名字 存下的课文再排一遍，只留谚文
\NewDocumentCommand\kragain{O{}m}{
  \par\begingroup\keys_set:nn{krbook/text}{size=10.5,lead=19,#1}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax
  \directlua{krbook.again("#2")}\par\endgroup}
\ExplSyntaxOff
% 对话：说话人的名字悬在左边，写在每段开头
\newcommand\say[1]{\hangindent3.2em\hangafter1\noindent\makebox[3.2em][l]{\fontsize{9.3pt}{12pt}\selectfont\kosans\bfseries\color{krslate}#1}\ignorespaces}
% 存下的课文有多少个词节
\newcommand\krcount[1]{\directlua{tex.sprint(krbook.words(krbook.texts["#1"]))}}
% 汉字、日语音读、韩语读音，三样不拆行
\newcommand\kry[3]{\mbox{\krhan{#1} \ja{#2} \ko{#3}}}
\newcommand\kryomi[3]{\kry{#1}{#2}{#3}\hskip1.1em plus.4em minus.2em\penalty0 }
\newcommand\krwords[1]{\directlua{tex.sprint(krbook.words("\luaescapestring{\detokenize{#1}}"))}}
% 音高线：\pitch{가구}{LH}，L 低、H 高，一个音节一个字母
\newcommand\pitch[2]{\leavevmode\begingroup\setbox0\hbox{\ko{#1}}\hbox{\directlua{krbook.pitch("#2",\number\wd0,\number\ht0)}\box0}\endgroup}
\newcommand\colorlevel[1]{\directlua{krbook.level=#1}}
\newcommand\hanjamode[1]{\directlua{krbook.hanja="#1"}}

% ---------- 边栏 ----------
\newbox\kr@notebox
\newcommand\kr@noattr{\attribute\kr@markattr-"7FFFFFFF\relax\attribute\kr@headattr-"7FFFFFFF\relax\attribute\kr@fullattr-"7FFFFFFF\relax}
\newcommand\side[1]{\begingroup
  \setbox\kr@notebox\vtop{\hsize\krmarginw\linewidth\hsize\columnwidth\hsize\zhsetup\fontsize{8pt}{12.5pt}\selectfont
    \kr@noattr\color@begingroup\normalcolor\parindent0pt\raggedright\hangindent1em\hangafter1\leavevmode #1\par\color@endgroup}%
  \directlua{if not krbook.dry then krbook.note(\number\kr@notebox) end}\endgroup}
% 生词：一行放得下就全写在一行，放不下就把“中文｜日语”另起一行
\newcommand\krglossline[3]{\setbox0\hbox{#1\hskip.5em #2\krbar\ja{#3}}\setbox2\hbox{#1}%
  \ifdim\wd0>\hsize \ifdim\wd2>\hsize\unhbox2\else\box2\fi\hfil\break\hbox{#2}\krbar\ja{#3}\else\if\relax\detokenize{#3}\relax #1\hskip.5em #2\else\unhbox0 \fi\fi}
\newcommand\krbar{｜}
% 给索引记页码：w 生词、g 语法、u 课。表格换行时 TeX 会先展开下一格的开头，不加 \protected 记号就落到格子外面
\protected\def\krx#1#2{\directlua{krbook.xmark("#1","\luaescapestring{\detokenize{#2}}")}}
\newcommand\g[1]{\side{\directlua{krbook.gloss("\luaescapestring{#1}")}}\krx{w}{#1}}  % 生词，内容取自词库
\newcommand\gphrase[3]{\side{\krglossline{\ko{#1}}{#2}{#3}}}                       % 词组：韩文、中文、日语
\newcommand\gform[2]{\side{\setbox0\hbox{{\color{krgram}\ko{#1}}}\setbox2\hbox{\ja{#2}}% 语法形式，只给日语对应
  \copy0 \ifdim\dimexpr\wd0+\wd2+.5em>\hsize\hfil\break\else\hskip.5em\fi\unhbox2 }}
\newcommand\sidenote[2]{\side{\textbf{#1}\par\hangindent0pt\hangafter1\relax #2}}
\newcommand\sidewarn[2]{\side{\fboxsep1.4mm\hangindent0pt\hskip0pt\colorbox{krwarnbg}{\parbox[t]{\dimexpr\krmarginw-2.8mm}{\raggedright\textbf{#1}\par #2}}}}

% ---------- 通栏 ----------
% full 是不跨页的盒子；wide 是可跨页的通栏正文
\newenvironment{full}{\par\hbox attr\kr@fullattr=1 to\hsize\bgroup\begin{minipage}{\fullw}\parindent0pt}{\end{minipage}\hss\egroup}
\newenvironment{wide}{\par\attribute\kr@fullattr=1 \hsize\fullw\linewidth\fullw\columnwidth\fullw}{\par}

% ---------- 册、部、课 ----------
% 标题、学完能做、汉字线等都取自 data/units.tsv，课文文件里只写课号
\newif\ifkr@book      % 正在编整册
\newif\ifkr@afterpart % 刚排完分部标题，下一课接在同一页
\newif\ifkr@inunit    % 前面是写好的课或测试，后面的卡片要另起一页
\newcommand\kr@hunit{} \newcommand\kr@hpart{} \newcommand\kr@hbook{韩语DLC}
\newcommand\krvolume[1]{\directlua{krbook.set_volume(#1)}} % 0 是附册；定义 \krvol 册号、\krvolname 册名、\krvoltopic 内容、\krvollevel 程度
\newcommand\kr@endpage{\directlua{krbook.chapter_end=true}\clearpage\directlua{krbook.chapter_end=false}}
\newcommand\kr@recto{\kr@endpage\ifodd\c@page\else\directlua{krbook.chapter_end=true}\thispagestyle{empty}\null\clearpage\directlua{krbook.chapter_end=false}\fi}
\newcommand\kr@dest[1]{\pdfextension dest name{#1} xyz\relax}
\newcommand\kr@outline[3]{\pdfextension outline goto name{#1} count #2{\directlua{tex.sprint(-2,krbook.utf16("\luaescapestring{#3}"))}}\relax}
\newcommand\kr@numbox[3]{\colorbox{krslate}{\hbox to#1{\hss\vrule width0pt height#2 depth2.8mm{\color{white}\sffamily\bfseries #3}\hss}}}
\newcommand\kr@openunit{\ifkr@afterpart\global\kr@afterpartfalse\vspace{4mm}\else\kr@endpage\fi\global\kr@inunittrue\directlua{krbook.cards=false}}
\newcommand\kr@opencard{\par\ifkr@inunit\kr@endpage\global\kr@inunitfalse\else\ifkr@afterpart\vspace{5mm}\else\addvspace{7mm plus3mm minus2mm}\fi\fi\global\kr@afterpartfalse\directlua{krbook.cards=true}}
\newcommand\kr@band[5]{% 数字框里的字、标题、副标题、第一行、第二行
  \begin{full}\fboxsep0pt
    \colorbox{krslatebg}{\begin{minipage}{\fullw}\kern3.2mm\hskip4mm
      \begin{minipage}[c]{15mm}\kr@numbox{13mm}{10.2mm}{\fontsize{23pt}{23pt}\selectfont #1}\end{minipage}%
      \begin{minipage}[c]{120mm}{\sffamily\bfseries\fontsize{17pt}{23pt}\selectfont #2}\hfill{\fontsize{10pt}{14pt}\selectfont #3}\\[1.2mm]
        \fontsize{9.3pt}{14pt}\selectfont #4\par #5\end{minipage}\par\kern3.2mm\end{minipage}}%
  \end{full}\par\nobreak\vspace{3mm}}
\newcommand\lesson[1]{\kr@openunit
  \directlua{krbook.open_unit("#1")}\setcounter{krq}{0}%
  \kr@dest{kru#1}\kr@outline{kru#1}{0}{\kr@uplain}\krx{u}{#1}%
  \gdef\kr@hunit{\kr@uname\quad\kr@utitle}\addcontentsline{toc}{krunit}{#1}%
  \kr@band{#1}{\kr@utitle}{\kr@usub}{\textbf{学完能做}\enspace\kr@ugoal}{\textbf{要先会}\enspace\kr@upre}}
% 分部标题：另起一页，后面直接排第一课。前面是计划卡片、这一页还空着一大半，就接着排
% 第二、三册很厚，要在两部分之间分成上下两本装订，所以第二部分从右页开始
\newcommand\krpart[1]{\par
  \ifnum\krvol>1 \ifnum#1>1 \kr@recto\fi\fi
  \ifkr@inunit\kr@endpage\else\ifdim\pagetotal>0pt \ifdim\dimexpr\pagegoal-\pagetotal<100mm \kr@endpage\else\addvspace{12mm}\fi\fi\fi
  \global\kr@inunitfalse\directlua{krbook.open_part("#1")}%
  \kr@dest{krp#1}\kr@outline{krp#1}{\kr@pcount}{\kr@pname\space\kr@ptitle}%
  \gdef\kr@hpart{\kr@pname\quad\kr@ptitle}\gdef\kr@hunit{\kr@prange}\addcontentsline{toc}{krpart}{#1}%
  \begin{full}\fboxsep0pt\colorbox{krslate}{\hbox to\fullw{\vrule width0pt height8.6mm depth4.4mm\hskip4mm\color{white}\sffamily
    {\fontsize{10pt}{14pt}\selectfont\kr@pname}\hskip4mm{\bfseries\fontsize{17pt}{23pt}\selectfont\kr@ptitle}\hfil{\fontsize{10pt}{14pt}\selectfont\kr@prange}\hskip4mm}}\par
    \vspace{2.6mm}\parindent2em\kr@pintro\par\end{full}\par\global\kr@afterparttrue}
% 还没写的课：一张计划卡片，几课排在一页
\newcommand\krcard[1]{\kr@opencard
  \directlua{krbook.open_unit("#1")}\kr@dest{kru#1}\kr@outline{kru#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{\kr@prange}\addcontentsline{toc}{krunit}{#1}%
  \kr@cardhead{#1}{\krx{u}{#1}\kr@utitle}{\kr@usub}\begin{wide}\directlua{krbook.card("#1")}\end{wide}}
\newcommand\krtestcard[1]{\kr@opencard
  \directlua{krbook.open_test("#1")}\kr@dest{krt#1}\kr@outline{krt#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{\kr@prange}\addcontentsline{toc}{krtest}{#1}%
  \kr@cardhead{测}{\kr@utitle}{\kr@usub}\begin{wide}\directlua{krbook.testcard("#1")}\end{wide}}
\newcommand\kr@cardhead[3]{%
  \begingroup\attribute\kr@headattr=1 \hbox attr\kr@fullattr=1 to\hsize{\fboxsep0pt\colorbox{krslatebg}{\hbox to\fullw{\kr@numbox{10mm}{6mm}{\fontsize{13pt}{13pt}\selectfont #1}\hskip3mm
    {\sffamily\bfseries\fontsize{13pt}{17pt}\selectfont #2}\hskip4mm{\fontsize{9.3pt}{14pt}\selectfont #3}\hfil{\fontsize{8pt}{10pt}\selectfont\sffamily\color{krslate}未写}\hskip3mm}}\hss}\endgroup\nobreak\vspace{1.4mm}}
\newcommand\krrow[2]{\par{\hangindent17mm\hangafter1\noindent\fontsize{9.3pt}{15.6pt}\selectfont\makebox[17mm][l]{\sffamily\bfseries #1}\rightskip0pt plus1fil\relax#2\par}}
% 卡片里的语法：形式和日语尽量不拆开
\newcommand\krform[2]{\setbox0\hbox{{\color{krgram}\ko{#1}}\hskip.45em\ja{#2}}\ifdim\wd0>\dimexpr\hsize-17mm{\color{krgram}\ko{#1}}\hskip.45em\ja{#2}\else\box0 \fi}
\newcommand\krformsep{\hskip1.3em plus.8em minus.3em\relax}
% 阶段测试和模拟考试：答案写在 krtestkey 里，自动排到书末。第一册第 30 课是模拟考试，也用 krtestkey
\newcommand\krtest[1]{\kr@openunit
  \directlua{krbook.open_test("#1")}\setcounter{krq}{0}%
  \kr@dest{krt#1}\kr@outline{krt#1}{0}{\kr@uplain}\krx{t}{#1}%
  \gdef\kr@hunit{\kr@utitle}\addcontentsline{toc}{krtest}{#1}%
  \kr@band{测}{\kr@utitle}{\kr@usub}{\textbf{题量}\enspace\kr@ugoal}{\textbf{过关}\enspace\kr@upre}}
% \sect[颜色]{标题}：hanja 汉字、gram 语法、sound 发音，其余用 slate
\newcommand\sect[2][slate]{\par\addvspace{4.2mm plus1.2mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{11.5pt}{16pt}\selectfont\color{kr#1}\rule[-.16em]{3.4pt}{1.08em}\hskip2mm #2\par}\nobreak\vspace{1mm}}
\newcommand\subsect[1]{\par\addvspace{2.6mm plus.6mm minus.4mm}{\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{10pt}{15pt}\selectfont #1\par}\nobreak\vspace{.4mm}}
% 语法条目：形式、日语对应
\newcommand\grammar[2]{\par\addvspace{3mm plus1mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\fboxsep1.4mm\colorbox{krgrambg}{\hbox to\dimexpr\hsize-2.8mm{{\color{krgram}\kosetup\kosans\bfseries\fontsize{13pt}{17pt}\selectfont\krx{g}{#1}\directlua{krbook.form("\luaescapestring{\detokenize{#1}}")}}\hfil{\fontsize{10pt}{17pt}\selectfont\ja{#2}}}}\par}\nobreak\vspace{1.4mm}}
\newcommand\trap[1]{\par\addvspace{2mm}\noindent{\fboxsep2mm\colorbox{krwarnbg}{\parbox{\dimexpr\hsize-4mm}{\fontsize{9.3pt}{15.6pt}\selectfont\textbf{陷阱}\enspace #1}}}\par\addvspace{2mm}}

% ---------- 表格 ----------
% 列型用 L、C、R，单元格不会自动折行；放得进正文栏就用正文栏，放不下用通栏，再放不下就报错
% \begin{krtab}[color=gram,split]{LLL}{表头 & 表头 & 表头} 内容 \end{krtab}
% 词表的行：\vocab[列名][并排数]{课}{分组}
\NewDocumentCommand\vocab{O{谚文,汉字,发音,日语,中文,提示}O{1}mm}{\directlua{krbook.vocab("#3","#4","#1",#2)}}
\newcommand\kr@cf{}
\newcolumntype{L}{>{\kr@cf}l}\newcolumntype{C}{>{\kr@cf}c}\newcolumntype{R}{>{\kr@cf}r}
\newbox\kr@tab
\newdimen\kr@target
\newcount\kr@cols
\newcommand\krline[1]{\noalign{{\color{krslate}\hrule height #1}}}
\newcommand\krgroup[1]{\noalign{\gdef\kr@cf{}}\krline{.3pt}\multicolumn{\kr@cols}{@{\hskip1.6mm}l}{\attribute\kr@headattr=1 \sffamily\bfseries #1}\\}
\newcommand\cellstack[1]{\begin{tabular}[c]{@{}l@{}}#1\end{tabular}}
\ExplSyntaxOn
\tl_new:N\l_kr_tcolor_tl \tl_new:N\l_kr_tsize_tl \tl_new:N\l_kr_tlead_tl
\bool_new:N\l_kr_split_bool
\keys_define:nn{krbook/tab}{
  color.tl_set:N=\l_kr_tcolor_tl, size.tl_set:N=\l_kr_tsize_tl, lead.tl_set:N=\l_kr_tlead_tl,
  split.bool_set:N=\l_kr_split_bool, split.default:n=true,
  color.initial:n=slate, size.initial:n=9.3, lead.initial:n=15.6 }
\cs_new_protected:Npn\kr_build_table:nnn #1#2#3{
  \setbox\kr@tab\hbox{\fontsize{\l_kr_tsize_tl pt}{\l_kr_tlead_tl pt}\selectfont
    \gdef\kr@cf{\sffamily\bfseries}
    \begin{tabular}{@{\hskip1.6mm}#1@{\hskip1.6mm}}\krline{.8pt}#2\\\krline{.4pt}\noalign{\gdef\kr@cf{}}#3\krline{.8pt}\end{tabular}}
  \directlua{krbook.tablehead(\number\kr@tab,"\l_kr_tcolor_tl bg")}}
\NewDocumentEnvironment{krtab}{O{}mm+b}{
  \par\addvspace{2.6mm}\begingroup\keys_set:nn{krbook/tab}{#1}
  \tabcolsep1.5mm\kr@cols=\tl_count:n{#2}\relax
  \directlua{krbook.dry=true}\kr_build_table:nnn{#2}{#3}{#4}\directlua{krbook.dry=false}
  \ifdim\wd\kr@tab>\fullw
    \ClassError{krbook}{表格太宽：\the\wd\kr@tab，通栏只有 \the\fullw}{减列或缩短文字，不要让单元格折行。}
  \fi
  \ifdim\wd\kr@tab>\hsize\kr@target\fullw\else\kr@target\hsize\fi
  \ifnum\kr@cols>1 \advance\tabcolsep\dimexpr(\kr@target-\wd\kr@tab)/(2*\kr@cols-2)\relax\fi
  \kr_build_table:nnn{#2}{#3}{#4}
  \ifdim\kr@target>\hsize\def\kr@tattr{1}\else\def\kr@tattr{0}\fi
  \bool_if:NTF\l_kr_split_bool
    {\penalty\z@\directlua{krbook.splittable(\number\kr@tab,\kr@tattr)}}
    {\hbox attr\kr@fullattr=\kr@tattr~to\hsize{\box\kr@tab\hss}}
  \endgroup\par\addvspace{2.2mm}}{}
\ExplSyntaxOff

% ---------- 例句 ----------
% \ex{韩文}{日文}、\exok、\exno：日文放得下就并排，放不下就换到下一行。两种排法都按通栏对齐，左页的例句才不会左右错开
\newbox\kr@exa\newbox\kr@exb
\newdimen\kr@excol\kr@excol=67mm
\newcommand\kr@ex[4]{\par
  \setbox\kr@exa\hbox{\fontsize{10.5pt}{18pt}\selectfont\makebox[4.6mm][l]{#1}\K{#2}}%
  \setbox\kr@exb\hbox{\fontsize{9.3pt}{18pt}\selectfont\ja{#3}#4}%
  \ifdim\ht\kr@exa>13pt \vskip.9mm\relax\fi % 有注音的一行，和上一行拉开一点
  \ifdim\wd\kr@exa>\kr@excol\kr@exstack\else\ifdim\wd\kr@exb>\dimexpr\fullw-\kr@excol-2mm\kr@exstack\else
    \hbox attr\kr@fullattr=1 to\hsize{\vrule width0pt height11.6pt depth5pt\hbox to\dimexpr\kr@excol+2mm{\box\kr@exa\hfil}\box\kr@exb\hss}\fi\fi}
\newcommand\kr@exstack{\hbox attr\kr@fullattr=1 to\hsize{\vrule width0pt height11.6pt depth4pt\box\kr@exa\hss}\nobreak
  \hbox attr\kr@fullattr=1 to\hsize{\vrule width0pt height9pt depth5pt\hskip4.6mm\box\kr@exb\hss}}
\newcommand\ex[2]{\kr@ex{}{#1}{#2}{}}
\newcommand\exok[2]{\kr@ex{○}{#1}{#2}{}}
\newcommand\exno[2]{\kr@ex{×}{#1}{}{#2}\nobreak} % 错句后面跟着对的，两句不分在两页

% ---------- 习题 ----------
\newcounter{krq}
\def\@listi{\leftmargin2em\labelwidth1.4em\labelsep.6em\topsep.6mm\parsep0pt\itemsep0pt}\let\@listI\@listi
\newcommand\question[1]{\par\addvspace{1.8mm}\refstepcounter{krq}{\hangindent6mm\hangafter1\noindent\makebox[6mm][l]{\sffamily\bfseries\thekrq}#1\par}}
\newcommand\questionkeep[1]{\question{#1}\nobreak} % 后面跟表格时用，题目不和表格分家
% 四个选项按最宽的一个自动排成 4、2、1 列
\newcommand\choices[4]{\nobreak\begingroup\kosetup\fontsize{10.5pt}{17.5pt}\selectfont
  \setbox0\vbox{\halign{##\cr① #1\cr② #2\cr③ #3\cr④ #4\cr}}\dimen0\dimexpr\hsize-6mm\relax\dimen2\dimexpr\wd0+3mm\relax
  \def\kr@c##1##2{\hbox to\dimen4{##1 ##2\hss}}%
  \ifdim4\dimen2<\dimen0 \dimen4\dimexpr\dimen0/4\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}\kr@c③{#3}\kr@c④{#4}}%
  \else\ifdim2\dimen2<\dimen0 \dimen4\dimexpr\dimen0/2\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}\kr@c④{#4}}%
  \else\dimen4\dimen0\hbox{\hskip6mm\kr@c①{#1}}\nobreak\hbox{\hskip6mm\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}}\nobreak\hbox{\hskip6mm\kr@c④{#4}}\fi\fi
  \endgroup}
% 一串词，空格隔开，可以在词之间换行
\newcommand\krlist[1]{\directlua{for w in ("\luaescapestring{\detokenize{#1}}"):gmatch("\csstring\%S+") do tex.sprint("\\mbox{\\ko{"..w.."}}\\hskip1.1em plus.4em minus.3em\\penalty0 ") end}\unskip}
% 描红格，放在课末，行数按剩余版面自动定
\newcommand\kr@cell[2]{\fboxsep0pt\fboxrule.35pt{\color{krslate!45}\fbox{\hbox to11.2mm{\hss\vrule width0pt height8.1mm depth3.1mm{\color{#1}\kosetup\kosans\fontsize{23pt}{23pt}\selectfont #2}\hss}}}\hskip-.35pt}
\newcommand\kr@row[1]{\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nointerlineskip\kern-.35pt}
\newcommand\writegrid[2]{\krsinglenotes\par\penalty\z@\directlua{krbook.grid("\luaescapestring{\detokenize{#2}}","#1")}\par}
\newcommand\blank[1][3em]{\mbox{(\hspace{#1})}}
% 站牌：谚文、汉字、罗马字。\krsigns{\krsign{창동}{倉洞}{Chang-dong}…}，一行放四块，按通栏排
\newcommand\krsign[3]{\hbox to35.5mm{\fboxsep0pt\fboxrule.4pt{\color{krslate}\fbox{\vbox{\hsize35.2mm\hrule height1.1mm
  \hbox to\hsize{\hss\vrule width0pt height8.4mm depth2.2mm{\color{black}\kosetup\kosans\bfseries\fontsize{17pt}{17pt}\selectfont #1}\hss}%
  \hbox to\hsize{\hss\vrule width0pt height3mm depth1.7mm{\krhan{\fontsize{9.3pt}{9.3pt}\selectfont #2}\hskip2mm\color{krslate}\normalfont\fontsize{8pt}{8pt}\selectfont #3}\hss}}}}\hss}\hskip1mm\relax}
\newcommand\krsigns[1]{\par\addvspace{2mm}\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nobreak\vskip-.4mm\relax}
% 汉文原文，字形用韩国的写法
\newenvironment{original}{\par\addvspace{1.6mm}\begingroup\leftskip1em\rightskip1em\parindent0pt\hanjafont\fontsize{11.5pt}{20pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
% 命令行，照原样排
\newenvironment{krcode}{\par\addvspace{1.6mm}\begingroup\obeylines\obeyspaces\parindent1em\ttfamily\fontsize{9.3pt}{15pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
% 小字
\newenvironment{krsmall}{\par\begingroup\parindent0pt\fontsize{8pt}{13pt}\selectfont\raggedright}{\par\endgroup}

% ---------- 排到书末的内容 ----------
% krtestkey 测试答案，\krcredit 一篇阅读的出处，krorigin 例句等零散材料的出处，\krcite 引用文献（条目在 data/refs.tsv）
\ExplSyntaxOn
\tl_new:N\g_kr_keys_tl \tl_new:N\g_kr_origins_tl
\NewDocumentEnvironment{krtestkey}{+b}{\tl_gput_right:Ne\g_kr_keys_tl{\exp_not:N\kr_key_head:n{\exp_not:V\kr@utitle}\exp_not:n{#1\par}\tl_if_empty:NF\kr@ufail{\exp_not:n{\textbf{没过关}\quad}\exp_not:V\kr@ufail\exp_not:N\par}}}{}
\NewDocumentEnvironment{krorigin}{+b}{\tl_gput_right:Ne\g_kr_origins_tl{\exp_not:N\kr_origin:nn{\kr@uname}{\exp_not:n{#1}}}}{}
% \krcredit{篇名}{作者和出处}：在阅读下面排一行，书末“材料出处”再列一次，带网址。做法、协议和条件查 data/，不用自己写
\NewDocumentCommand\krcredit{mm}{\directlua{krbook.credit("\luaescapestring{\detokenize{#1}}")}
  \par\addvspace{1.2mm}{\noindent\fontsize{8pt}{13pt}\selectfont\color{krslate}\kr@crdo #2。\kr@crlic。\par}
  \tl_gput_right:Ne\g_kr_origins_tl{\exp_not:N\kr_origin:nn{\kr@uname}{\exp_not:V\kr@crdo\exp_not:n{#2。}\exp_not:V\kr@crlic\exp_not:n{。\krurl}{\exp_not:V\kr@crurl}}}}
\cs_new_protected:Npn\kr_key_head:n #1{\subsect{#1}}
\cs_new_protected:Npn\kr_origin:nn #1#2{\par\addvspace{1.2mm}\noindent\textbf{#1}\quad #2\par}
\NewDocumentCommand\krkeys{}{\tl_if_empty:NTF\g_kr_keys_tl{\krnone{测试还没写，答案写好以后排在这里。}}{\begin{krsmall}\tl_use:N\g_kr_keys_tl\end{krsmall}}}
\NewDocumentCommand\krorigins{}{\tl_if_empty:NTF\g_kr_origins_tl{\krnone{还没有收录材料。}}{\begin{krsmall}\kroriginnote\tl_use:N\g_kr_origins_tl\ifkr@book\directlua{krbook.licenses()}\fi\end{krsmall}}}
\NewDocumentCommand\krsinglenotes{}{\ifkr@book\else
  \tl_if_empty:NF\g_kr_keys_tl{\sect{答案}\krkeys}\tl_gclear:N\g_kr_keys_tl
  \directlua{if~krbook.cited()~then~tex.sprint("\\sect{参考文献}\\krrefs")~end}
  \tl_if_empty:NF\g_kr_origins_tl{\sect{出处}\krorigins}\tl_gclear:N\g_kr_origins_tl\directlua{krbook.clearcites()}\fi}
\ExplSyntaxOff
\newcommand\kroriginnote{课文、练习和没有列在下面的例句都由本书自编。汉字词的写法和读音据《标准国语大辞典》核对。Tatoeba 的例句取自 tatoeba.org，协议是 \directlua{krbook.license("CC-BY-2.0-FR")}，作者都自认是韩语母语者。数字是句子编号，后面是作者。本书删改过，词尾换成了学过的形式。\par}
\newcommand\krlictext[1]{\par\addvspace{1.2mm}\noindent\textbf{协议全文}\quad #1\par}
\newcommand\krtopicrows{\directlua{krbook.topics()}}
\newcommand\krlimitrows{\directlua{krbook.limits()}}
\newcommand\krnone[1]{{\color{krslate}\noindent #1\par}}
\newcommand\krlinknote{协议不许改动的材料，还有录音和视频，请到原网站看}
\newcommand\krlinks{\begin{krsmall}\directlua{krbook.links()}\end{krsmall}}
\newcommand\krlinkrow[5]{\par\hangindent18mm\hangafter1\noindent\makebox[18mm][l]{#1}《#2》#3\quad #4\quad\krurl{#5}\par}
\newcommand\krdate{\number\year-\two@digits\month-\two@digits\day}
\newcommand\krvolumerows{\directlua{krbook.volumes()}}
\newcommand\krledger{\directlua{krbook.ledger()}}
\newcommand\krnum[2]{\directlua{krbook.count("#1","#2")}} % 数据表里符合条件的行数：\krnum{grammar.tsv}{册=1,讲法=平移}
\newcommand\krprogress{\directlua{krbook.progress()}}
\newcommand\krcite[1]{\directlua{krbook.cite("#1")}}
\newcommand\krrefs{\begin{krsmall}\directlua{krbook.refs()}\end{krsmall}}
\newcommand\krurl[1]{\directlua{krbook.url("\luaescapestring{\detokenize{#1}}")}} % 可以点开的网址，长了能在斜杠后面换行
\newcommand\krhref[2]{\directlua{krbook.link("\luaescapestring{\detokenize{#1}}")}#2\pdfextension endlink\relax}
\newcommand\krgoto[2]{\leavevmode\pdfextension startlink attr{/Border[0 0 0]} goto name{#1}\relax #2\pdfextension endlink\relax}

% ---------- 整册：前部、正文、书末 ----------
\newcommand\krfront{\kr@booktrue\directlua{krbook.infront=true}\kr@width{\fullw}\pagenumbering{roman}}
\newcommand\krmain{\kr@recto\directlua{krbook.front_done()}\kr@width{108mm}\pagenumbering{arabic}}
\newcommand\krback{\kr@endpage\directlua{krbook.cards=false}\krwidepages\gdef\kr@hpart{书末}}
\newcommand\krwidepages{\kr@width{\fullw}\global\let\kr@openchapter\kr@flow}
% 前言、凡例、索引等的标题：\krchapter[小字说明]{标题}。书末接着上一节排，剩的地方不到 70 mm 才另起一页
% \penalty0 让 TeX 先把放不下的几行送到下一页，再量还剩多少
\newcommand\kr@flow{\par\ifdim\pagetotal>0pt \penalty\z@\fi\ifdim\pagetotal>0pt \ifdim\dimexpr\pagegoal-\pagetotal<70mm \kr@endpage\else\addvspace{9mm}\fi\fi}
\let\kr@openchapter\kr@endpage
\newcommand\krchapter[2][]{\kr@openchapter\kr@chapter{#2}{#1}}
\newcommand\kr@chapter[2]{\edef\kr@tmp{krc\directlua{krbook.nchap=(krbook.nchap or 0)+1 tex.sprint(krbook.nchap)}}%
  \kr@dest{\kr@tmp}\kr@outline{\kr@tmp}{0}{#1}\gdef\kr@hunit{#1}\addcontentsline{toc}{krchap}{#1}%
  \begingroup\attribute\kr@headattr=1 \hbox to\hsize{\vrule width0pt height15pt depth7.5pt{\sffamily\bfseries\fontsize{17pt}{23pt}\selectfont\color{krslate}#1}\hfil{\fontsize{9.3pt}{14pt}\selectfont #2}}%
  \nobreak\hrule height.8pt\endgroup\nobreak\vspace{3.4mm}}
% 按 data/units.tsv 的顺序排完全册：写好的课收进来，没写的排计划卡片
\newcommand\krunits{\directlua{krbook.units_all()}}
\newcommand\krcontents{\kr@endpage{\let\addcontentsline\@gobblethree\kr@chapter{目录}{\directlua{if krbook.unwritten() > 0 then tex.sprint("灰色的课还没写，正文里先放一张计划卡片") end}}}\@starttoc{toc}}
\newcommand*\l@krchap[2]{\directlua{krbook.tocchap("\luaescapestring{#1}","#2")}}
\newcommand*\l@krpart[2]{\directlua{krbook.tocpart("#1","#2")}}
\newcommand*\l@krunit[2]{\directlua{krbook.tocunit("#1","#2")}}
\newcommand*\l@krtest[2]{\directlua{krbook.toctest("#1","#2")}}
\newcommand\kr@tocpart[3]{\par\addvspace{3mm}\hbox to\hsize{\vrule width0pt height10pt depth4.6pt{\sffamily\fontsize{10pt}{14pt}\selectfont\color{krslate}#1\quad\textbf{#2}\hfil #3}}\nobreak\hrule height.4pt\nobreak\vspace{1mm}}
% 号码、标题、学完能做、页码、颜色
\newcommand\kr@tocrow[5]{\par{\noindent\fontsize{9.3pt}{15.2pt}\selectfont\setbox0\hbox{#2}\hbox to\hsize{{\color{#5}\hbox to7mm{\sffamily #1\hss}\ifdim\wd0<54mm \hbox to54mm{#2\hfil}\else#2\hskip3mm\fi{\fontsize{8pt}{12pt}\selectfont #3}\hfil\hskip2mm#4}}\par}}
% 索引的一条：页码靠右。放不下时页码换到下一行，还是靠右
\newcommand\kridx[2]{\par\hangindent1em\hangafter1\noindent #1\nobreak\hfill\penalty50\hskip.6em\null\nobreak\hfill\hbox{#2}\par}
\newcommand\kridxhead[1]{\par\addvspace{2mm}{\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{10pt}{14pt}\selectfont\ko{\kosans\bfseries #1}\par}\nobreak}
\newcommand\krindex[1]{\begin{multicols}{\directlua{tex.sprint(krbook.index_columns["#1"])}}\columnsep5mm\raggedright\parindent0pt\fontsize{8pt}{13pt}\selectfont\directlua{krbook.index["#1"]()}\end{multicols}}

% ---------- 页眉页脚 ----------
% 外侧是课名和页码，内侧是书名或部名。整册的颜色说明在凡例里，单编一课时才印在页脚
\newcommand\kr@legend{\ifkr@book\else\directlua{if krbook.level >= 3 then tex.sprint("\\krlegendtext") end}\fi}
\newcommand\krlegendtext{\krhan{\kosans 漢}\,汉字\quad\ko{\krgram{는}}\,助词和词尾\quad\ko{\krtarget{서}}\,本课新语法\quad{\begingroup\directlua{krbook.newmark("sound")}\ko{ㅇㅇ}\endgroup}\,读音和拼写不同}
\newcommand\kr@small{\kr@noattr\zhsetup\normalcolor\fontsize{8pt}{10pt}\selectfont\sffamily}
\newcommand\kr@folio{{\normalfont\fontsize{10pt}{10pt}\selectfont\thepage}}
\def\ps@kr{%
  \def\@oddhead{\kr@small\hbox to\fullw{\kr@hpart\hfill\kr@hunit}\hss}%
  \def\@oddfoot{\kr@small\hbox to\fullw{\kr@legend\hfill\kr@folio}\hss}%
  \def\@evenhead{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{\kr@hunit\hfill\kr@hbook}\hss}%
  \def\@evenfoot{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{\kr@folio\hfill\kr@legend}\hss}}
\pagestyle{kr}
% 分页发生在通栏或标题里时，页眉页脚的盒子会带上那里的标记，出页时被当成通栏再移一次，所以排页眉前先清掉
\AtBeginDocument{\output\expandafter{\expandafter\kr@noattr\the\output}}
\renewcommand\normalsize{\fontsize{10pt}{17pt}\selectfont}\normalsize
\parindent2em\raggedbottom\frenchspacing\clubpenalty10000\widowpenalty10000
\AtEndDocument{\krsinglenotes\directlua{krbook.chapter_end=true}}
% 阅读器打开整册时，左右两页并排显示
\AddToHook{enddocument/afterlastpage}{\pdfextension info{/Title (\directlua{tex.sprint(-2,krbook.utf16(krbook.title()))}) /Subject (\directlua{tex.sprint(-2,krbook.utf16("CC BY-NC 4.0，另有注明的除外"))})}%
  \ifkr@book\pdfextension catalog{/PageLayout/TwoPageRight/PageMode/UseOutlines \directlua{tex.sprint(-2,krbook.pagelabels())}}\fi
  \directlua{krbook.finish()}}
