import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../providers.dart';
import '../onboarding/onboarding_page.dart';
import 'ai_config_page.dart';
import 'backup_page.dart';
import 'profile_edit_page.dart';

/// 我的页
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const appVersion = '1.2.0';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final slots = ref.watch(aiSlotServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28, top: 4),
        children: [
          // 身体档案卡
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: GradientCard(
              gradient: AppGradients.primaryDeep,
              borderRadius: BorderRadius.circular(24),
              padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileEditPage()),
              ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      (profile?.name.isNotEmpty == true ? profile!.name : '我')
                          .characters
                          .first,
                      style: const TextStyle(
                        fontSize: 24,
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile?.name ?? '未设置',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          profile == null
                              ? '点击完善身体档案'
                              : [
                                  '${profile.sex == 'male' ? '男' : '女'} ${profile.age}岁',
                                  '${fmtWeight(profile.heightCm)}cm',
                                  '目标：${goalFrom(profile.goal).label}',
                                  activityFrom(profile.activityLevel).label.split('（').first,
                                ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white70),
                ],
              ),
            ),
          ),
          const SectionHeader(title: '设置'),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const IconBadge(
                    icon: Icons.auto_awesome_rounded,
                    color: AppColors.amber,
                  ),
                  title: const Text('AI 配置'),
                  subtitle: Text(
                    slots.anyReady
                        ? '已配置 · 食物识别${slots.readyFor(AiSlotService.slotVision) ? '✓' : '✗'} 计划生成${slots.readyFor(AiSlotService.slotPlan) ? '✓' : '✗'}'
                        : '未配置，点此设置接口与模型',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AiConfigPage()),
                  ),
                ),
                const Divider(height: 1, indent: 66, endIndent: 14),
                ListTile(
                  leading: const IconBadge(
                    icon: Icons.cloud_sync_rounded,
                    color: AppColors.blue,
                  ),
                  title: const Text('备份与电脑联动'),
                  subtitle: const Text('微信一键备份到电脑 / 恢复 / 局域网传输',
                      style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BackupPage()),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader(title: '关于'),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const IconBadge(
                    icon: Icons.menu_book_rounded,
                    color: AppColors.primary,
                  ),
                  title: const Text('使用说明'),
                  subtitle: const Text('如何获得 API Key、导入计划等',
                      style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  onTap: () => _showHelp(context),
                ),
                const Divider(height: 1, indent: 66, endIndent: 14),
                ListTile(
                  leading: const IconBadge(
                    icon: Icons.restart_alt_rounded,
                    color: AppColors.accent,
                  ),
                  title: const Text('重新进行初始设置'),
                  subtitle: const Text('修改基本信息也可在上方档案卡进入',
                      style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const OnboardingPage()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.fitness_center_rounded, size: 15, color: AppColors.primary),
                  SizedBox(width: 5),
                  Text(
                    '健身管家 v$appVersion',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 4),
              Text(
                '数据仅存本机，可通过备份迁移',
                style: TextStyle(fontSize: 11, color: Color(0xFF93A29A)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showHelp(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('如何获得 API Key', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              SizedBox(height: 8),
              Text('1. DeepSeek：打开 platform.deepseek.com → 注册 → API Keys → 创建并复制\n'
                  '2. 智谱 GLM：打开 bigmodel.cn → 注册 → API 密钥 → 复制\n'
                  '3. OpenCode：打开 opencode.ai/auth 获取 Key，在「AI 配置」里选 OpenCode 预设即可\n'
                  '前两者都有免费/赠送额度，复制后粘贴到「AI 配置」对应接口即可。\n\n'
                  '食物拍照识别建议用视觉模型（如 deepseek 的 vision 模型或 glm-4.6v）。\n'
                  '生成计划用文本模型（如 deepseek-chat 或 glm-4.6）。\n'),
              SizedBox(height: 14),
              Text('数据与备份', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              SizedBox(height: 8),
              Text('所有数据保存在手机本地。「备份与电脑联动」可以把全部数据打包发送到电脑微信，'
                  '换手机时把备份文件发回手机，点开即可恢复。\n'),
              SizedBox(height: 14),
              Text('使用建议', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              SizedBox(height: 8),
              Text('· 每天用「拍照识别」记录三餐，AI 会自动学习你的常吃食物\n'
                  '· 每周至少称一次体重，AI 生成计划时会参考趋势\n'
                  '· 训练时点「开始训练」逐组打卡，历史一目了然'),
            ],
          ),
        ),
      ),
    );
  }
}
