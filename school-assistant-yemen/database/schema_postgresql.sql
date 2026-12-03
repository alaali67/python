BEGIN;

CREATE TABLE alembic_version (
    version_num VARCHAR(32) NOT NULL, 
    CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num)
);

-- Running upgrade  -> 0001

CREATE TABLE audit_log (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36), 
    user_id VARCHAR(36), 
    action VARCHAR(60) NOT NULL, 
    entity VARCHAR(40), 
    record_id VARCHAR(36), 
    details JSON NOT NULL, 
    ip VARCHAR(64), 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id)
);

CREATE INDEX ix_audit_log_created_at ON audit_log (created_at);

CREATE INDEX ix_audit_log_school_id ON audit_log (school_id);

CREATE INDEX ix_audit_log_user_id ON audit_log (user_id);

CREATE TABLE permissions (
    code VARCHAR(60) NOT NULL, 
    description VARCHAR(200) NOT NULL, 
    PRIMARY KEY (code)
);

CREATE TABLE roles (
    code VARCHAR(40) NOT NULL, 
    name_ar VARCHAR(100) NOT NULL, 
    name_en VARCHAR(100) NOT NULL, 
    PRIMARY KEY (code)
);

CREATE TABLE schools (
    id VARCHAR(36) NOT NULL, 
    code VARCHAR(40) NOT NULL, 
    name VARCHAR(200) NOT NULL, 
    name_en VARCHAR(200), 
    governorate VARCHAR(100), 
    district VARCHAR(100), 
    address VARCHAR(300), 
    phone VARCHAR(50), 
    logo_path VARCHAR(300), 
    status VARCHAR(20) NOT NULL, 
    is_demo BOOLEAN NOT NULL, 
    pilot_confirmed BOOLEAN NOT NULL, 
    finance_enabled BOOLEAN NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    UNIQUE (code)
);

CREATE INDEX ix_schools_updated_at ON schools (updated_at);

CREATE TABLE users (
    id VARCHAR(36) NOT NULL, 
    username VARCHAR(80) NOT NULL, 
    full_name VARCHAR(200) NOT NULL, 
    email VARCHAR(200), 
    phone VARCHAR(50), 
    password_hash VARCHAR(200), 
    is_super BOOLEAN NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    activation_code_hash VARCHAR(200), 
    activation_expires TIMESTAMP WITHOUT TIME ZONE, 
    token_version INTEGER NOT NULL, 
    is_demo BOOLEAN NOT NULL, 
    last_login_at TIMESTAMP WITHOUT TIME ZONE, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id)
);

CREATE INDEX ix_users_updated_at ON users (updated_at);

CREATE UNIQUE INDEX ix_users_username ON users (username);

CREATE TABLE academic_years (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    name VARCHAR(50) NOT NULL, 
    start_date DATE, 
    end_date DATE, 
    is_current BOOLEAN NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (id, school_id), 
    UNIQUE (school_id, name)
);

CREATE INDEX ix_academic_years_school_id ON academic_years (school_id);

CREATE INDEX ix_academic_years_updated_at ON academic_years (updated_at);

CREATE TABLE announcements (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    kind VARCHAR(20) NOT NULL, 
    title VARCHAR(300) NOT NULL, 
    body TEXT NOT NULL, 
    audience JSON NOT NULL, 
    created_by VARCHAR(36) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(created_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_announcements_school_id ON announcements (school_id);

CREATE INDEX ix_announcements_updated_at ON announcements (updated_at);

CREATE TABLE conflict_log (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    entity VARCHAR(40) NOT NULL, 
    record_id VARCHAR(36) NOT NULL, 
    op_id VARCHAR(64) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    client_base_version INTEGER, 
    server_version INTEGER, 
    client_data JSON NOT NULL, 
    server_data JSON NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    resolved_by VARCHAR(36), 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(resolved_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(user_id) REFERENCES users (id)
);

CREATE INDEX ix_conflict_log_school_id ON conflict_log (school_id);

CREATE INDEX ix_conflict_log_updated_at ON conflict_log (updated_at);

CREATE TABLE devices (
    id VARCHAR(36) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    device_id VARCHAR(100) NOT NULL, 
    name VARCHAR(200), 
    last_seen TIMESTAMP WITHOUT TIME ZONE, 
    revoked BOOLEAN NOT NULL, 
    wipe_requested BOOLEAN NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(user_id) REFERENCES users (id), 
    UNIQUE (user_id, device_id)
);

CREATE INDEX ix_devices_updated_at ON devices (updated_at);

CREATE INDEX ix_devices_user_id ON devices (user_id);

CREATE TABLE expenses (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    category VARCHAR(100) NOT NULL, 
    amount FLOAT NOT NULL, 
    day DATE NOT NULL, 
    receipt_no VARCHAR(50), 
    description VARCHAR(300), 
    created_by VARCHAR(36) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(created_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_expenses_school_id ON expenses (school_id);

CREATE INDEX ix_expenses_updated_at ON expenses (updated_at);

CREATE TABLE grading_configurations (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    name VARCHAR(100) NOT NULL, 
    weights JSON NOT NULL, 
    pass_percent FLOAT NOT NULL, 
    absent_counts_as_zero BOOLEAN NOT NULL, 
    officially_approved BOOLEAN NOT NULL, 
    is_active BOOLEAN NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_grading_configurations_school_id ON grading_configurations (school_id);

CREATE INDEX ix_grading_configurations_updated_at ON grading_configurations (updated_at);

CREATE TABLE guardians (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    full_name VARCHAR(200) NOT NULL, 
    phone VARCHAR(50), 
    relation VARCHAR(50), 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (id, school_id)
);

CREATE INDEX ix_guardians_school_id ON guardians (school_id);

CREATE INDEX ix_guardians_updated_at ON guardians (updated_at);

CREATE TABLE library_items (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36), 
    title VARCHAR(300) NOT NULL, 
    item_type VARCHAR(30) NOT NULL, 
    grade_level INTEGER, 
    subject_name VARCHAR(100), 
    term VARCHAR(30), 
    part VARCHAR(30), 
    edition VARCHAR(50), 
    publication_year VARCHAR(10), 
    source VARCHAR(300), 
    verification_status VARCHAR(20) NOT NULL, 
    created_by VARCHAR(36) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(created_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_library_items_school_id ON library_items (school_id);

CREATE INDEX ix_library_items_updated_at ON library_items (updated_at);

CREATE TABLE messages (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    sender_id VARCHAR(36) NOT NULL, 
    recipient_id VARCHAR(36) NOT NULL, 
    subject VARCHAR(300) NOT NULL, 
    body TEXT NOT NULL, 
    read_at TIMESTAMP WITHOUT TIME ZONE, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(recipient_id) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(sender_id) REFERENCES users (id)
);

CREATE INDEX ix_messages_recipient_id ON messages (recipient_id);

CREATE INDEX ix_messages_school_id ON messages (school_id);

CREATE INDEX ix_messages_sender_id ON messages (sender_id);

CREATE INDEX ix_messages_updated_at ON messages (updated_at);

CREATE TABLE notifications (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36), 
    user_id VARCHAR(36) NOT NULL, 
    title VARCHAR(300) NOT NULL, 
    body TEXT, 
    kind VARCHAR(30) NOT NULL, 
    ref_id VARCHAR(36), 
    read_at TIMESTAMP WITHOUT TIME ZONE, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(user_id) REFERENCES users (id)
);

CREATE INDEX ix_notifications_school_id ON notifications (school_id);

CREATE INDEX ix_notifications_updated_at ON notifications (updated_at);

CREATE INDEX ix_notifications_user_id ON notifications (user_id);

CREATE TABLE processed_operations (
    op_id VARCHAR(64) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36), 
    device_id VARCHAR(100), 
    entity VARCHAR(40) NOT NULL, 
    record_id VARCHAR(36), 
    status VARCHAR(20) NOT NULL, 
    result JSON NOT NULL, 
    client_created_at VARCHAR(40), 
    processed_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (op_id), 
    FOREIGN KEY(user_id) REFERENCES users (id)
);

CREATE INDEX ix_processed_operations_user_id ON processed_operations (user_id);

CREATE TABLE revenues (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    category VARCHAR(100) NOT NULL, 
    amount FLOAT NOT NULL, 
    day DATE NOT NULL, 
    receipt_no VARCHAR(50), 
    description VARCHAR(300), 
    created_by VARCHAR(36) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(created_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_revenues_school_id ON revenues (school_id);

CREATE INDEX ix_revenues_updated_at ON revenues (updated_at);

CREATE TABLE role_permissions (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36), 
    role_code VARCHAR(40) NOT NULL, 
    permission_code VARCHAR(60) NOT NULL, 
    allowed BOOLEAN NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(permission_code) REFERENCES permissions (code), 
    FOREIGN KEY(role_code) REFERENCES roles (code), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (school_id, role_code, permission_code)
);

CREATE INDEX ix_role_permissions_school_id ON role_permissions (school_id);

CREATE TABLE school_settings (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    key VARCHAR(80) NOT NULL, 
    value JSON NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (school_id, key)
);

CREATE INDEX ix_school_settings_school_id ON school_settings (school_id);

CREATE INDEX ix_school_settings_updated_at ON school_settings (updated_at);

CREATE TABLE stages (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    name VARCHAR(100) NOT NULL, 
    "order" INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (id, school_id)
);

CREATE INDEX ix_stages_school_id ON stages (school_id);

CREATE INDEX ix_stages_updated_at ON stages (updated_at);

CREATE TABLE students (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    student_no VARCHAR(50) NOT NULL, 
    full_name VARCHAR(200) NOT NULL, 
    gender VARCHAR(10), 
    birth_date DATE, 
    enrollment_date DATE, 
    status VARCHAR(20) NOT NULL, 
    notes TEXT, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (id, school_id), 
    UNIQUE (school_id, student_no)
);

CREATE INDEX ix_students_full_name ON students (full_name);

CREATE INDEX ix_students_school_id ON students (school_id);

CREATE INDEX ix_students_updated_at ON students (updated_at);

CREATE TABLE subjects (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    name VARCHAR(100) NOT NULL, 
    code VARCHAR(30), 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    UNIQUE (id, school_id), 
    UNIQUE (school_id, name)
);

CREATE INDEX ix_subjects_school_id ON subjects (school_id);

CREATE INDEX ix_subjects_updated_at ON subjects (updated_at);

CREATE TABLE submissions (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    teacher_user_id VARCHAR(36) NOT NULL, 
    kind VARCHAR(30) NOT NULL, 
    ref_id VARCHAR(36), 
    title VARCHAR(300) NOT NULL, 
    note TEXT, 
    status VARCHAR(20) NOT NULL, 
    submitted_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(teacher_user_id) REFERENCES users (id)
);

CREATE INDEX ix_submissions_school_id ON submissions (school_id);

CREATE INDEX ix_submissions_teacher_user_id ON submissions (teacher_user_id);

CREATE INDEX ix_submissions_updated_at ON submissions (updated_at);

CREATE TABLE sync_log (
    id VARCHAR(36) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    device_id VARCHAR(100), 
    direction VARCHAR(10) NOT NULL, 
    accepted INTEGER NOT NULL, 
    rejected INTEGER NOT NULL, 
    conflicts INTEGER NOT NULL, 
    duplicates INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(user_id) REFERENCES users (id)
);

CREATE INDEX ix_sync_log_created_at ON sync_log (created_at);

CREATE INDEX ix_sync_log_user_id ON sync_log (user_id);

CREATE TABLE teacher_attendance (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    teacher_user_id VARCHAR(36) NOT NULL, 
    day DATE NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    note VARCHAR(300), 
    recorded_by VARCHAR(36) NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(recorded_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(teacher_user_id) REFERENCES users (id), 
    UNIQUE (school_id, teacher_user_id, day)
);

CREATE INDEX ix_teacher_attendance_school_id ON teacher_attendance (school_id);

CREATE INDEX ix_teacher_attendance_updated_at ON teacher_attendance (updated_at);

CREATE TABLE teachers (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    employee_no VARCHAR(50), 
    qualification VARCHAR(200), 
    specialization VARCHAR(200), 
    hire_date DATE, 
    weekly_load INTEGER, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(user_id) REFERENCES users (id), 
    UNIQUE (school_id, user_id)
);

CREATE INDEX ix_teachers_school_id ON teachers (school_id);

CREATE INDEX ix_teachers_updated_at ON teachers (updated_at);

CREATE INDEX ix_teachers_user_id ON teachers (user_id);

CREATE TABLE user_school_memberships (
    id VARCHAR(36) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    role_code VARCHAR(40) NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(role_code) REFERENCES roles (code), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(user_id) REFERENCES users (id), 
    UNIQUE (user_id, school_id)
);

CREATE INDEX ix_user_school_memberships_school_id ON user_school_memberships (school_id);

CREATE INDEX ix_user_school_memberships_updated_at ON user_school_memberships (updated_at);

CREATE INDEX ix_user_school_memberships_user_id ON user_school_memberships (user_id);

CREATE TABLE academic_terms (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    year_id VARCHAR(36) NOT NULL, 
    name VARCHAR(50) NOT NULL, 
    "order" INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(year_id, school_id) REFERENCES academic_years (id, school_id), 
    UNIQUE (id, school_id)
);

CREATE INDEX ix_academic_terms_school_id ON academic_terms (school_id);

CREATE INDEX ix_academic_terms_updated_at ON academic_terms (updated_at);

CREATE TABLE announcement_reads (
    id VARCHAR(36) NOT NULL, 
    announcement_id VARCHAR(36) NOT NULL, 
    user_id VARCHAR(36) NOT NULL, 
    read_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(announcement_id) REFERENCES announcements (id), 
    FOREIGN KEY(user_id) REFERENCES users (id), 
    UNIQUE (announcement_id, user_id)
);

CREATE TABLE grades (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    stage_id VARCHAR(36), 
    name VARCHAR(100) NOT NULL, 
    level INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(stage_id, school_id) REFERENCES stages (id, school_id), 
    UNIQUE (id, school_id), 
    UNIQUE (school_id, level)
);

CREATE INDEX ix_grades_school_id ON grades (school_id);

CREATE INDEX ix_grades_updated_at ON grades (updated_at);

CREATE TABLE library_files (
    id VARCHAR(36) NOT NULL, 
    item_id VARCHAR(36) NOT NULL, 
    filename VARCHAR(300) NOT NULL, 
    stored_path VARCHAR(500) NOT NULL, 
    size INTEGER NOT NULL, 
    sha256 VARCHAR(64) NOT NULL, 
    content_type VARCHAR(100) NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(item_id) REFERENCES library_items (id)
);

CREATE INDEX ix_library_files_item_id ON library_files (item_id);

CREATE INDEX ix_library_files_updated_at ON library_files (updated_at);

CREATE TABLE student_guardians (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    student_id VARCHAR(36) NOT NULL, 
    guardian_id VARCHAR(36) NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(guardian_id, school_id) REFERENCES guardians (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(student_id, school_id) REFERENCES students (id, school_id), 
    UNIQUE (student_id, guardian_id)
);

CREATE INDEX ix_student_guardians_school_id ON student_guardians (school_id);

CREATE TABLE submission_reviews (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    submission_id VARCHAR(36) NOT NULL, 
    reviewer_id VARCHAR(36) NOT NULL, 
    action VARCHAR(20) NOT NULL, 
    comment TEXT, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(reviewer_id) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(submission_id) REFERENCES submissions (id)
);

CREATE INDEX ix_submission_reviews_school_id ON submission_reviews (school_id);

CREATE INDEX ix_submission_reviews_submission_id ON submission_reviews (submission_id);

CREATE TABLE classes (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    grade_id VARCHAR(36) NOT NULL, 
    year_id VARCHAR(36) NOT NULL, 
    name VARCHAR(100) NOT NULL, 
    section VARCHAR(20) NOT NULL, 
    room VARCHAR(50), 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(grade_id, school_id) REFERENCES grades (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(year_id, school_id) REFERENCES academic_years (id, school_id), 
    UNIQUE (id, school_id)
);

CREATE INDEX ix_classes_school_id ON classes (school_id);

CREATE INDEX ix_classes_updated_at ON classes (updated_at);

CREATE TABLE attendance (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    class_id VARCHAR(36) NOT NULL, 
    subject_id VARCHAR(36) NOT NULL, 
    student_id VARCHAR(36) NOT NULL, 
    day DATE NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    note VARCHAR(300), 
    recorded_by VARCHAR(36) NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(recorded_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(student_id, school_id) REFERENCES students (id, school_id), 
    FOREIGN KEY(subject_id, school_id) REFERENCES subjects (id, school_id), 
    UNIQUE (student_id, day, subject_id)
);

CREATE INDEX ix_att_class_day ON attendance (class_id, day);

CREATE INDEX ix_attendance_class_id ON attendance (class_id);

CREATE INDEX ix_attendance_day ON attendance (day);

CREATE INDEX ix_attendance_school_id ON attendance (school_id);

CREATE INDEX ix_attendance_student_id ON attendance (student_id);

CREATE INDEX ix_attendance_updated_at ON attendance (updated_at);

CREATE TABLE exams (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    year_id VARCHAR(36) NOT NULL, 
    term_id VARCHAR(36), 
    class_id VARCHAR(36) NOT NULL, 
    subject_id VARCHAR(36) NOT NULL, 
    name VARCHAR(200) NOT NULL, 
    exam_type VARCHAR(30) NOT NULL, 
    exam_date DATE, 
    max_mark FLOAT NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    created_by VARCHAR(36) NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(created_by) REFERENCES users (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(subject_id, school_id) REFERENCES subjects (id, school_id), 
    FOREIGN KEY(term_id, school_id) REFERENCES academic_terms (id, school_id), 
    FOREIGN KEY(year_id, school_id) REFERENCES academic_years (id, school_id), 
    UNIQUE (id, school_id)
);

CREATE INDEX ix_exams_class_id ON exams (class_id);

CREATE INDEX ix_exams_school_id ON exams (school_id);

CREATE INDEX ix_exams_updated_at ON exams (updated_at);

CREATE TABLE final_results (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    year_id VARCHAR(36) NOT NULL, 
    class_id VARCHAR(36) NOT NULL, 
    student_id VARCHAR(36) NOT NULL, 
    config_id VARCHAR(36) NOT NULL, 
    details JSON NOT NULL, 
    total FLOAT, 
    max_total FLOAT, 
    percentage FLOAT, 
    result VARCHAR(20) NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    approved_by VARCHAR(36), 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(approved_by) REFERENCES users (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(config_id) REFERENCES grading_configurations (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(student_id, school_id) REFERENCES students (id, school_id), 
    FOREIGN KEY(year_id, school_id) REFERENCES academic_years (id, school_id), 
    UNIQUE (year_id, student_id)
);

CREATE INDEX ix_final_results_school_id ON final_results (school_id);

CREATE INDEX ix_final_results_updated_at ON final_results (updated_at);

CREATE TABLE lesson_plans (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    teacher_user_id VARCHAR(36) NOT NULL, 
    plan_type VARCHAR(20) NOT NULL, 
    subject_id VARCHAR(36), 
    class_id VARCHAR(36), 
    title VARCHAR(300) NOT NULL, 
    plan_date DATE, 
    content JSON NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    admin_feedback TEXT, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(subject_id, school_id) REFERENCES subjects (id, school_id), 
    FOREIGN KEY(teacher_user_id) REFERENCES users (id)
);

CREATE INDEX ix_lesson_plans_school_id ON lesson_plans (school_id);

CREATE INDEX ix_lesson_plans_teacher_user_id ON lesson_plans (teacher_user_id);

CREATE INDEX ix_lesson_plans_updated_at ON lesson_plans (updated_at);

CREATE TABLE student_enrollments (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    student_id VARCHAR(36) NOT NULL, 
    class_id VARCHAR(36) NOT NULL, 
    year_id VARCHAR(36) NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    start_date DATE, 
    end_date DATE, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(student_id, school_id) REFERENCES students (id, school_id), 
    FOREIGN KEY(year_id, school_id) REFERENCES academic_years (id, school_id)
);

CREATE INDEX ix_student_enrollments_class_id ON student_enrollments (class_id);

CREATE INDEX ix_student_enrollments_school_id ON student_enrollments (school_id);

CREATE INDEX ix_student_enrollments_student_id ON student_enrollments (student_id);

CREATE INDEX ix_student_enrollments_updated_at ON student_enrollments (updated_at);

CREATE TABLE teacher_assignments (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    teacher_user_id VARCHAR(36) NOT NULL, 
    class_id VARCHAR(36) NOT NULL, 
    subject_id VARCHAR(36) NOT NULL, 
    active BOOLEAN NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(subject_id, school_id) REFERENCES subjects (id, school_id), 
    FOREIGN KEY(teacher_user_id) REFERENCES users (id), 
    UNIQUE (teacher_user_id, class_id, subject_id)
);

CREATE INDEX ix_teacher_assignments_school_id ON teacher_assignments (school_id);

CREATE INDEX ix_teacher_assignments_teacher_user_id ON teacher_assignments (teacher_user_id);

CREATE INDEX ix_teacher_assignments_updated_at ON teacher_assignments (updated_at);

CREATE TABLE timetables (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    class_id VARCHAR(36) NOT NULL, 
    subject_id VARCHAR(36) NOT NULL, 
    teacher_user_id VARCHAR(36) NOT NULL, 
    weekday INTEGER NOT NULL, 
    period INTEGER NOT NULL, 
    room VARCHAR(50), 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(class_id, school_id) REFERENCES classes (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(subject_id, school_id) REFERENCES subjects (id, school_id), 
    FOREIGN KEY(teacher_user_id) REFERENCES users (id), 
    UNIQUE (class_id, weekday, period), 
    UNIQUE (teacher_user_id, weekday, period)
);

CREATE INDEX ix_timetables_school_id ON timetables (school_id);

CREATE INDEX ix_timetables_updated_at ON timetables (updated_at);

CREATE TABLE student_marks (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    exam_id VARCHAR(36) NOT NULL, 
    student_id VARCHAR(36) NOT NULL, 
    mark FLOAT, 
    mark_status VARCHAR(20) NOT NULL, 
    entered_by VARCHAR(36) NOT NULL, 
    locked BOOLEAN NOT NULL, 
    version INTEGER NOT NULL, 
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    PRIMARY KEY (id), 
    FOREIGN KEY(entered_by) REFERENCES users (id), 
    FOREIGN KEY(exam_id, school_id) REFERENCES exams (id, school_id), 
    FOREIGN KEY(school_id) REFERENCES schools (id), 
    FOREIGN KEY(student_id, school_id) REFERENCES students (id, school_id), 
    UNIQUE (exam_id, student_id)
);

CREATE INDEX ix_student_marks_exam_id ON student_marks (exam_id);

CREATE INDEX ix_student_marks_school_id ON student_marks (school_id);

CREATE INDEX ix_student_marks_student_id ON student_marks (student_id);

CREATE INDEX ix_student_marks_updated_at ON student_marks (updated_at);

CREATE TABLE mark_history (
    id VARCHAR(36) NOT NULL, 
    school_id VARCHAR(36) NOT NULL, 
    mark_id VARCHAR(36) NOT NULL, 
    old_mark FLOAT, 
    new_mark FLOAT, 
    old_status VARCHAR(20), 
    new_status VARCHAR(20), 
    changed_by VARCHAR(36) NOT NULL, 
    changed_at TIMESTAMP WITHOUT TIME ZONE NOT NULL, 
    reason VARCHAR(300), 
    PRIMARY KEY (id), 
    FOREIGN KEY(changed_by) REFERENCES users (id), 
    FOREIGN KEY(mark_id) REFERENCES student_marks (id), 
    FOREIGN KEY(school_id) REFERENCES schools (id)
);

CREATE INDEX ix_mark_history_mark_id ON mark_history (mark_id);

CREATE INDEX ix_mark_history_school_id ON mark_history (school_id);

INSERT INTO alembic_version (version_num) VALUES ('0001') RETURNING alembic_version.version_num;

COMMIT;

