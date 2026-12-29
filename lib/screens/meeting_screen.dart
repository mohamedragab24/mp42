import '../services/api_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/meeting.dart';
import '../services/meeting_service.dart';
import '../widgets/post_session_prompt.dart';

class MeetingScreen extends StatelessWidget {
  final String requestId;
  const MeetingScreen({super.key, required this.requestId});

  bool _isParticipant(Map<String, dynamic> d) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null && (d['mustafhemId'] == uid || d['mufhemId'] == uid);
  }

  /// AND-04: نفس حوار الشكوى المشترك (نوع + رقم مرجعي).
  Future<void> _complain(BuildContext context) => showSessionComplaintDialog(context, requestId);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('istifhams').doc(requestId).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final data = snap.data!.data();
        if (data == null) return const Scaffold(body: Center(child: Text('المحاضرة غير موجودة')));
        final meeting = Meeting.fromMap(requestId, data);
        final time = meeting.meetingTime;
        return Scaffold(
          appBar: AppBar(title: const Text('المحاضرة المباشرة')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.video_call, size: 80),
                  const SizedBox(height: 16),
                  Text(meeting.title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(time == null ? 'لم يتم تحديد الموعد' : time.toLocal().toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    // الزر مفعّل دائمًا: الجلسة تفتح في أي وقت (مفيش حجب بموعد في التطبيق)
                    onPressed: () => MeetingService().joinFlow(context, meeting),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('دخول المحاضرة'),
                  ),
                  if (_isParticipant(data)) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => _complain(context),
                      icon: const Icon(Icons.report_gmailerrorred_outlined),
                      label: const Text('تقديم شكوى على الجلسة'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
