// Written by tool/home_examples.dart. Do not edit.

/// Shared answers of `GET /users/me/home`, by state.
const homeExamples = <String, String>{
  'both-normal': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "starts_at": "2027-01-08T15:00:00Z",
      "ends_at": "2027-01-08T16:00:00Z"
    },
    "session_days": [
      "2027-01-08",
      "2027-01-12"
    ],
    "assignment": {
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "parts": [
        {
          "part": "new_memorization",
          "range": {
            "surah_id": 67,
            "from_ayah": 23,
            "to_ayah": 30
          },
          "set_at": "2027-01-05T16:10:00Z"
        },
        {
          "part": "revision",
          "range": {
            "surah_id": 68,
            "from_ayah": 1,
            "to_ayah": 33
          },
          "set_at": "2027-01-05T16:10:00Z"
        }
      ],
      "completes_surah_id": 67
    },
    "improvement": {
      "recitation_id": "24000000-0000-4000-8000-000000000014",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "good",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "أحسنت، انتبه للمدود."
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 14,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 2
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5
  },
  "circles": {
    "can_assess": true,
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "starts_at": "2027-01-07T18:00:00Z",
      "ends_at": "2027-01-07T19:00:00Z"
    },
    "session_days": [
      "2027-01-07",
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": [
        {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        }
      ]
    },
    "waiting": {
      "join_requests": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 2
        }
      ],
      "excuses": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 1,
          "request_id": "24000000-0000-4000-8000-00000000003c"
        }
      ],
      "assessments": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "circle_name": "حلقة الهدى",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "needs_you": [
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        },
        "days_since": 23,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-00000000002a",
          "display_name": "عمر"
        },
        "days_since": 16,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        "days_since": 14,
        "has_recited": false
      }
    ],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "surah_to_watch": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "surah_id": 80,
      "weak_grade_count": 5,
      "student_count": 4
    }
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-00000000001e"
      },
      "count": 4,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "created_at": "2027-01-07T14:40:00Z"
    },
    {
      "type": "grade_posted",
      "source_ref": {
        "type": "recitation_log",
        "id": "24000000-0000-4000-8000-000000000014"
      },
      "notification_id": "24000000-0000-4000-8000-00000000001f",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "created_at": "2027-01-05T15:30:00Z"
    },
    {
      "type": "excuse_decided",
      "source_ref": {
        "type": "excuse_request",
        "id": "24000000-0000-4000-8000-000000000020"
      },
      "notification_id": "24000000-0000-4000-8000-000000000021",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "excuse_status": "approved",
      "session_starts_at": "2027-01-02T15:00:00Z",
      "created_at": "2027-01-04T18:00:00Z"
    }
  ]
}
''',
  'both-weak-grade': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "starts_at": "2027-01-08T15:00:00Z",
      "ends_at": "2027-01-08T16:00:00Z"
    },
    "session_days": [
      "2027-01-08",
      "2027-01-12"
    ],
    "assignment": {
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "parts": [
        {
          "part": "new_memorization",
          "range": {
            "surah_id": 67,
            "from_ayah": 23,
            "to_ayah": 30
          },
          "set_at": "2027-01-05T16:10:00Z"
        },
        {
          "part": "revision",
          "range": {
            "surah_id": 68,
            "from_ayah": 1,
            "to_ayah": 33
          },
          "set_at": "2027-01-05T16:10:00Z"
        }
      ],
      "completes_surah_id": 67
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 14,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 2
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5,
    "weak_grade": {
      "recitation_id": "24000000-0000-4000-8000-000000000015",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "good",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "needs_review",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "راجع المدود في الآيات الأخيرة."
    },
    "proof": {
      "recitation_id": "24000000-0000-4000-8000-000000000016",
      "range": {
        "surah_id": 71,
        "from_ayah": 1,
        "to_ayah": 28
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-11-03T15:20:00Z"
        },
        {
          "grade": "excellent",
          "completed_at": "2026-12-15T15:20:00Z"
        }
      ]
    }
  },
  "circles": {
    "can_assess": true,
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "starts_at": "2027-01-07T18:00:00Z",
      "ends_at": "2027-01-07T19:00:00Z"
    },
    "session_days": [
      "2027-01-07",
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": [
        {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        }
      ]
    },
    "waiting": {
      "join_requests": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 2
        }
      ],
      "excuses": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 1,
          "request_id": "24000000-0000-4000-8000-00000000003c"
        }
      ],
      "assessments": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "circle_name": "حلقة الهدى",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "needs_you": [
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        },
        "days_since": 23,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-00000000002a",
          "display_name": "عمر"
        },
        "days_since": 16,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        "days_since": 14,
        "has_recited": false
      }
    ],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "surah_to_watch": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "surah_id": 80,
      "weak_grade_count": 5,
      "student_count": 4
    }
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-00000000001e"
      },
      "count": 4,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "created_at": "2027-01-07T14:40:00Z"
    },
    {
      "type": "grade_posted",
      "source_ref": {
        "type": "recitation_log",
        "id": "24000000-0000-4000-8000-000000000014"
      },
      "notification_id": "24000000-0000-4000-8000-00000000001f",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "created_at": "2027-01-05T15:30:00Z"
    },
    {
      "type": "excuse_decided",
      "source_ref": {
        "type": "excuse_request",
        "id": "24000000-0000-4000-8000-000000000020"
      },
      "notification_id": "24000000-0000-4000-8000-000000000021",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "excuse_status": "approved",
      "session_starts_at": "2027-01-02T15:00:00Z",
      "created_at": "2027-01-04T18:00:00Z"
    }
  ]
}
''',
  'new-account': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "start": {
    "invitations": 0,
    "join_requests": 0,
    "journey": {
      "juz": [
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0
      ]
    }
  },
  "news": []
}
''',
  'staff-live': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "circles": {
    "can_assess": true,
    "session": {
      "state": "live",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "session_id": "24000000-0000-4000-8000-000000000047",
      "starts_at": "2027-01-07T15:58:00Z"
    },
    "session_days": [
      "2027-01-07",
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": [
        {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        }
      ]
    },
    "waiting": {
      "join_requests": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 2
        }
      ],
      "excuses": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 1,
          "request_id": "24000000-0000-4000-8000-00000000003c"
        }
      ],
      "assessments": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "circle_name": "حلقة الهدى",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "needs_you": [
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        },
        "days_since": 23,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-00000000002a",
          "display_name": "عمر"
        },
        "days_since": 16,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        "days_since": 14,
        "has_recited": false
      }
    ],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "surah_to_watch": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "surah_id": 80,
      "weak_grade_count": 5,
      "student_count": 4
    }
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-000000000022"
      },
      "count": 6,
      "circle_id": "24000000-0000-4000-8000-000000000003",
      "circle_name": "حلقة الهدى",
      "created_at": "2027-01-07T15:10:00Z"
    },
    {
      "type": "student_joined_circle",
      "source_ref": {
        "type": "circle",
        "id": "24000000-0000-4000-8000-000000000002"
      },
      "notification_id": "24000000-0000-4000-8000-000000000023",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "created_at": "2027-01-07T09:00:00Z"
    }
  ]
}
''',
  'staff-normal': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "circles": {
    "can_assess": true,
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "starts_at": "2027-01-07T18:00:00Z",
      "ends_at": "2027-01-07T19:00:00Z"
    },
    "session_days": [
      "2027-01-07",
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": [
        {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        }
      ]
    },
    "waiting": {
      "join_requests": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 2
        }
      ],
      "excuses": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "count": 1,
          "request_id": "24000000-0000-4000-8000-00000000003c"
        }
      ],
      "assessments": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "circle_name": "حلقة النور",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "circle_name": "حلقة الهدى",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "needs_you": [
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000028",
          "display_name": "يوسف"
        },
        "days_since": 23,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-00000000002a",
          "display_name": "عمر"
        },
        "days_since": 16,
        "has_recited": true
      },
      {
        "circle_id": "24000000-0000-4000-8000-000000000002",
        "circle_name": "حلقة النور",
        "student": {
          "student_id": "24000000-0000-4000-8000-000000000029",
          "display_name": "ليان"
        },
        "days_since": 14,
        "has_recited": false
      }
    ],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    },
    "surah_to_watch": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "surah_id": 80,
      "weak_grade_count": 5,
      "student_count": 4
    }
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-000000000022"
      },
      "count": 6,
      "circle_id": "24000000-0000-4000-8000-000000000003",
      "circle_name": "حلقة الهدى",
      "created_at": "2027-01-07T15:10:00Z"
    },
    {
      "type": "student_joined_circle",
      "source_ref": {
        "type": "circle",
        "id": "24000000-0000-4000-8000-000000000002"
      },
      "notification_id": "24000000-0000-4000-8000-000000000023",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "created_at": "2027-01-07T09:00:00Z"
    }
  ]
}
''',
  'staff-quiet': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "circles": {
    "can_assess": true,
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "starts_at": "2027-01-09T18:00:00Z",
      "ends_at": "2027-01-09T19:00:00Z"
    },
    "session_days": [
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": []
    },
    "waiting": {
      "join_requests": [],
      "excuses": [],
      "assessments": []
    },
    "needs_you": [],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    }
  },
  "news": []
}
''',
  'student-live': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "live",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "session_id": "24000000-0000-4000-8000-000000000046",
      "starts_at": "2027-01-07T15:58:00Z"
    },
    "session_days": [
      "2027-01-07",
      "2027-01-12"
    ],
    "assignment": {
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "parts": [
        {
          "part": "new_memorization",
          "range": {
            "surah_id": 67,
            "from_ayah": 23,
            "to_ayah": 30
          },
          "set_at": "2027-01-05T16:10:00Z"
        },
        {
          "part": "revision",
          "range": {
            "surah_id": 68,
            "from_ayah": 1,
            "to_ayah": 33
          },
          "set_at": "2027-01-05T16:10:00Z"
        }
      ],
      "completes_surah_id": 67
    },
    "improvement": {
      "recitation_id": "24000000-0000-4000-8000-000000000014",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "good",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "أحسنت، انتبه للمدود."
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 14,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 2
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-00000000001e"
      },
      "count": 4,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "created_at": "2027-01-07T14:40:00Z"
    },
    {
      "type": "grade_posted",
      "source_ref": {
        "type": "recitation_log",
        "id": "24000000-0000-4000-8000-000000000014"
      },
      "notification_id": "24000000-0000-4000-8000-00000000001f",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "created_at": "2027-01-05T15:30:00Z"
    },
    {
      "type": "excuse_decided",
      "source_ref": {
        "type": "excuse_request",
        "id": "24000000-0000-4000-8000-000000000020"
      },
      "notification_id": "24000000-0000-4000-8000-000000000021",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "excuse_status": "approved",
      "session_starts_at": "2027-01-02T15:00:00Z",
      "created_at": "2027-01-04T18:00:00Z"
    }
  ]
}
''',
  'student-normal': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "starts_at": "2027-01-08T15:00:00Z",
      "ends_at": "2027-01-08T16:00:00Z"
    },
    "session_days": [
      "2027-01-08",
      "2027-01-12"
    ],
    "assignment": {
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "parts": [
        {
          "part": "new_memorization",
          "range": {
            "surah_id": 67,
            "from_ayah": 23,
            "to_ayah": 30
          },
          "set_at": "2027-01-05T16:10:00Z"
        },
        {
          "part": "revision",
          "range": {
            "surah_id": 68,
            "from_ayah": 1,
            "to_ayah": 33
          },
          "set_at": "2027-01-05T16:10:00Z"
        }
      ],
      "completes_surah_id": 67
    },
    "improvement": {
      "recitation_id": "24000000-0000-4000-8000-000000000014",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "good",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "أحسنت، انتبه للمدود."
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 14,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 2
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-00000000001e"
      },
      "count": 4,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "created_at": "2027-01-07T14:40:00Z"
    },
    {
      "type": "grade_posted",
      "source_ref": {
        "type": "recitation_log",
        "id": "24000000-0000-4000-8000-000000000014"
      },
      "notification_id": "24000000-0000-4000-8000-00000000001f",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "created_at": "2027-01-05T15:30:00Z"
    },
    {
      "type": "excuse_decided",
      "source_ref": {
        "type": "excuse_request",
        "id": "24000000-0000-4000-8000-000000000020"
      },
      "notification_id": "24000000-0000-4000-8000-000000000021",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "excuse_status": "approved",
      "session_starts_at": "2027-01-02T15:00:00Z",
      "created_at": "2027-01-04T18:00:00Z"
    }
  ]
}
''',
  'student-quiet': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "starts_at": "2027-01-11T15:00:00Z",
      "ends_at": "2027-01-11T16:00:00Z"
    },
    "session_days": [
      "2027-01-11"
    ],
    "improvement": {
      "recitation_id": "24000000-0000-4000-8000-000000000014",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "good",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "أحسنت، انتبه للمدود."
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 16,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 0
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5
  },
  "news": []
}
''',
  'student-weak-grade': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "learning": {
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "starts_at": "2027-01-08T15:00:00Z",
      "ends_at": "2027-01-08T16:00:00Z"
    },
    "session_days": [
      "2027-01-08",
      "2027-01-12"
    ],
    "assignment": {
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "parts": [
        {
          "part": "new_memorization",
          "range": {
            "surah_id": 67,
            "from_ayah": 23,
            "to_ayah": 30
          },
          "set_at": "2027-01-05T16:10:00Z"
        },
        {
          "part": "revision",
          "range": {
            "surah_id": 68,
            "from_ayah": 1,
            "to_ayah": 33
          },
          "set_at": "2027-01-05T16:10:00Z"
        }
      ],
      "completes_surah_id": 67
    },
    "milestone": {
      "surah_id": 70,
      "ayah_count": 44,
      "covered_ayahs": 38
    },
    "revision": {
      "up_to_7": 14,
      "up_to_14": 9,
      "up_to_21": 7,
      "under_30": 5,
      "stale": 2
    },
    "journey": {
      "juz": [
        60,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        35,
        100
      ]
    },
    "steady_sessions": 5,
    "weak_grade": {
      "recitation_id": "24000000-0000-4000-8000-000000000015",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "steps": [
        {
          "grade": "good",
          "completed_at": "2026-12-22T15:20:00Z"
        },
        {
          "grade": "acceptable",
          "completed_at": "2026-12-29T15:25:00Z"
        },
        {
          "grade": "needs_review",
          "completed_at": "2027-01-05T15:30:00Z"
        }
      ],
      "note": "راجع المدود في الآيات الأخيرة."
    },
    "proof": {
      "recitation_id": "24000000-0000-4000-8000-000000000016",
      "range": {
        "surah_id": 71,
        "from_ayah": 1,
        "to_ayah": 28
      },
      "steps": [
        {
          "grade": "repeat",
          "completed_at": "2026-11-03T15:20:00Z"
        },
        {
          "grade": "excellent",
          "completed_at": "2026-12-15T15:20:00Z"
        }
      ]
    }
  },
  "news": [
    {
      "type": "group_message",
      "source_ref": {
        "type": "message",
        "id": "24000000-0000-4000-8000-00000000001e"
      },
      "count": 4,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "created_at": "2027-01-07T14:40:00Z"
    },
    {
      "type": "grade_posted",
      "source_ref": {
        "type": "recitation_log",
        "id": "24000000-0000-4000-8000-000000000014"
      },
      "notification_id": "24000000-0000-4000-8000-00000000001f",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "range": {
        "surah_id": 68,
        "from_ayah": 34,
        "to_ayah": 52
      },
      "created_at": "2027-01-05T15:30:00Z"
    },
    {
      "type": "excuse_decided",
      "source_ref": {
        "type": "excuse_request",
        "id": "24000000-0000-4000-8000-000000000020"
      },
      "notification_id": "24000000-0000-4000-8000-000000000021",
      "count": 1,
      "circle_id": "24000000-0000-4000-8000-000000000001",
      "circle_name": "حلقة الفجر",
      "excuse_status": "approved",
      "session_starts_at": "2027-01-02T15:00:00Z",
      "created_at": "2027-01-04T18:00:00Z"
    }
  ]
}
''',
  'supervisor-quiet': r'''
{
  "generated_at": "2027-01-07T16:00:00Z",
  "circles": {
    "can_assess": false,
    "session": {
      "state": "upcoming",
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "starts_at": "2027-01-09T18:00:00Z",
      "ends_at": "2027-01-09T19:00:00Z"
    },
    "session_days": [
      "2027-01-09",
      "2027-01-10",
      "2027-01-12"
    ],
    "readiness": {
      "student_count": 10,
      "without_assignment": []
    },
    "waiting": {
      "join_requests": [],
      "excuses": [],
      "assessments": []
    },
    "needs_you": [],
    "last_sessions": {
      "circle_id": "24000000-0000-4000-8000-000000000002",
      "circle_name": "حلقة النور",
      "sessions": [
        {
          "session_id": "24000000-0000-4000-8000-000000000032",
          "attended": 9,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000033",
          "attended": 8,
          "recited": 6,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000034",
          "attended": 10,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000035",
          "attended": 9,
          "recited": 5,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000036",
          "attended": 9,
          "recited": 7,
          "students": 10
        },
        {
          "session_id": "24000000-0000-4000-8000-000000000037",
          "attended": 10,
          "recited": 8,
          "students": 10
        }
      ]
    },
    "good_news": {
      "student_count": 3,
      "students": [
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002b",
            "display_name": "مريم"
          },
          "surah_id": 78
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000002",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002c",
            "display_name": "أنس"
          },
          "surah_id": 87
        },
        {
          "circle_id": "24000000-0000-4000-8000-000000000003",
          "student": {
            "student_id": "24000000-0000-4000-8000-00000000002d",
            "display_name": "هدى"
          },
          "surah_id": 96
        }
      ]
    }
  },
  "news": []
}
''',
};
