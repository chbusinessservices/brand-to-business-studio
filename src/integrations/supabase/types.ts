export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.1"
  }
  public: {
    Tables: {
      approval_decisions: {
        Row: {
          comments: string | null
          decided_at: string
          decided_by: string
          decision: Database["public"]["Enums"]["approval_status"]
          disclaimer_acknowledged: boolean
          file_version_id: string
          id: string
          review_request_id: string
          version_commented: string | null
        }
        ComputedFields: never
        Insert: {
          comments?: string | null
          decided_at?: string
          decided_by: string
          decision: Database["public"]["Enums"]["approval_status"]
          disclaimer_acknowledged: boolean
          file_version_id: string
          id?: string
          review_request_id: string
          version_commented?: string | null
        }
        Update: {
          comments?: string | null
          decided_at?: string
          decided_by?: string
          decision?: Database["public"]["Enums"]["approval_status"]
          disclaimer_acknowledged?: boolean
          file_version_id?: string
          id?: string
          review_request_id?: string
          version_commented?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "approval_decisions_file_version_id_fkey"
            columns: ["file_version_id"]
            isOneToOne: false
            referencedRelation: "file_versions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "approval_decisions_review_request_id_fkey"
            columns: ["review_request_id"]
            isOneToOne: true
            referencedRelation: "review_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "approval_decisions_review_version_fk"
            columns: ["review_request_id", "file_version_id"]
            isOneToOne: false
            referencedRelation: "review_requests"
            referencedColumns: ["id", "file_version_id"]
          },
        ]
      }
      audit_events: {
        Row: {
          action: string
          actor_id: string | null
          created_at: string
          id: string
          metadata: Json | null
          organization_id: string | null
          project_id: string | null
          target_id: string | null
          target_table: string
          version: number
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          id?: string
          metadata?: Json | null
          organization_id?: string | null
          project_id?: string | null
          target_id?: string | null
          target_table: string
          version?: number
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          id?: string
          metadata?: Json | null
          organization_id?: string | null
          project_id?: string | null
          target_id?: string | null
          target_table?: string
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "audit_events_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_events_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      clients: {
        Row: {
          company: string | null
          created_at: string
          created_by: string | null
          email: string
          id: string
          name: string
          organization_id: string
          phone: string | null
        }
        ComputedFields: never
        Insert: {
          company?: string | null
          created_at?: string
          created_by?: string | null
          email: string
          id?: string
          name: string
          organization_id: string
          phone?: string | null
        }
        Update: {
          company?: string | null
          created_at?: string
          created_by?: string | null
          email?: string
          id?: string
          name?: string
          organization_id?: string
          phone?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "clients_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      delivery_audit_events: {
        Row: {
          action: string
          actor_id: string | null
          created_at: string
          id: string
          metadata: NonNullable<Json>
          organization_id: string | null
          project_id: string | null
          target_id: string | null
          target_table: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          organization_id?: string | null
          project_id?: string | null
          target_id?: string | null
          target_table: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          id?: string
          metadata?: NonNullable<Json>
          organization_id?: string | null
          project_id?: string | null
          target_id?: string | null
          target_table?: string
        }
        Relationships: [
          {
            foreignKeyName: "delivery_audit_events_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "delivery_audit_events_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      file_versions: {
        Row: {
          created_at: string
          file_id: string
          id: string
          mime_type: string
          pillar: Database["public"]["Enums"]["trust_pillar"] | null
          size_bytes: number
          storage_path: string
          uploaded_by: string | null
          version_number: number
          visibility: Database["public"]["Enums"]["item_visibility"]
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          file_id: string
          id?: string
          mime_type: string
          pillar?: Database["public"]["Enums"]["trust_pillar"] | null
          size_bytes: number
          storage_path: string
          uploaded_by?: string | null
          version_number: number
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Update: {
          created_at?: string
          file_id?: string
          id?: string
          mime_type?: string
          pillar?: Database["public"]["Enums"]["trust_pillar"] | null
          size_bytes?: number
          storage_path?: string
          uploaded_by?: string | null
          version_number?: number
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "file_versions_file_id_fkey"
            columns: ["file_id"]
            isOneToOne: false
            referencedRelation: "files"
            referencedColumns: ["id"]
          },
        ]
      }
      files: {
        Row: {
          created_at: string
          created_by: string | null
          current_version_number: number
          id: string
          metadata: Json | null
          pillar: Database["public"]["Enums"]["trust_pillar"]
          project_id: string
          title: string
          visibility: Database["public"]["Enums"]["item_visibility"]
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          current_version_number?: number
          id?: string
          metadata?: Json | null
          pillar: Database["public"]["Enums"]["trust_pillar"]
          project_id: string
          title: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Update: {
          created_at?: string
          created_by?: string | null
          current_version_number?: number
          id?: string
          metadata?: Json | null
          pillar?: Database["public"]["Enums"]["trust_pillar"]
          project_id?: string
          title?: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "files_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      inquiries: {
        Row: {
          assigned_owner: string | null
          business_name: string
          created_at: string
          email: string
          id: string
          internal_notes: string | null
          ip_hash: string | null
          message: string
          name: string
          next_action: string | null
          notification_error: string | null
          notification_status: string
          service_interest: string[]
          source: string
          status: Database["public"]["Enums"]["inquiry_status"]
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_owner?: string | null
          business_name: string
          created_at?: string
          email: string
          id?: string
          internal_notes?: string | null
          ip_hash?: string | null
          message: string
          name: string
          next_action?: string | null
          notification_error?: string | null
          notification_status?: string
          service_interest?: string[]
          source?: string
          status?: Database["public"]["Enums"]["inquiry_status"]
          updated_at?: string
          website?: string | null
        }
        Update: {
          assigned_owner?: string | null
          business_name?: string
          created_at?: string
          email?: string
          id?: string
          internal_notes?: string | null
          ip_hash?: string | null
          message?: string
          name?: string
          next_action?: string | null
          notification_error?: string | null
          notification_status?: string
          service_interest?: string[]
          source?: string
          status?: Database["public"]["Enums"]["inquiry_status"]
          updated_at?: string
          website?: string | null
        }
        Relationships: []
      }
      internal_notes: {
        Row: {
          author_id: string
          body: string
          created_at: string
          id: string
          project_id: string | null
          updated_at: string | null
          visibility: string
        }
        ComputedFields: never
        Insert: {
          author_id: string
          body: string
          created_at?: string
          id?: string
          project_id?: string | null
          updated_at?: string | null
          visibility?: string
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          id?: string
          project_id?: string | null
          updated_at?: string | null
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "internal_notes_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      milestones: {
        Row: {
          created_at: string
          description: string | null
          due_date: string | null
          id: string
          pillar: Database["public"]["Enums"]["trust_pillar"]
          project_id: string
          requires_external_counsel: boolean
          status: string
          title: string
          visibility: Database["public"]["Enums"]["item_visibility"]
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          due_date?: string | null
          id?: string
          pillar: Database["public"]["Enums"]["trust_pillar"]
          project_id: string
          requires_external_counsel?: boolean
          status?: string
          title: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Update: {
          created_at?: string
          description?: string | null
          due_date?: string | null
          id?: string
          pillar?: Database["public"]["Enums"]["trust_pillar"]
          project_id?: string
          requires_external_counsel?: boolean
          status?: string
          title?: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "milestones_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      organization_invitations: {
        Row: {
          accepted_at: string | null
          accepted_by: string | null
          created_at: string
          created_by: string | null
          email: string
          expires_at: string
          id: string
          organization_id: string
          revoked_at: string | null
          role: Database["public"]["Enums"]["org_role"]
          token_hash: string
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          accepted_by?: string | null
          created_at?: string
          created_by?: string | null
          email: string
          expires_at: string
          id?: string
          organization_id: string
          revoked_at?: string | null
          role: Database["public"]["Enums"]["org_role"]
          token_hash: string
        }
        Update: {
          accepted_at?: string | null
          accepted_by?: string | null
          created_at?: string
          created_by?: string | null
          email?: string
          expires_at?: string
          id?: string
          organization_id?: string
          revoked_at?: string | null
          role?: Database["public"]["Enums"]["org_role"]
          token_hash?: string
        }
        Relationships: [
          {
            foreignKeyName: "organization_invitations_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      organization_memberships: {
        Row: {
          created_at: string
          id: string
          invited_by: string | null
          organization_id: string
          role: Database["public"]["Enums"]["org_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          invited_by?: string | null
          organization_id: string
          role: Database["public"]["Enums"]["org_role"]
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          invited_by?: string | null
          organization_id?: string
          role?: Database["public"]["Enums"]["org_role"]
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "organization_memberships_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      organizations: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          is_ch_internal: boolean
          name: string
          slug: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          is_ch_internal?: boolean
          name: string
          slug: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          is_ch_internal?: boolean
          name?: string
          slug?: string
        }
        Relationships: []
      }
      owner_allowlist: {
        Row: {
          created_at: string
          email: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
        }
        Update: {
          created_at?: string
          email?: string
        }
        Relationships: []
      }
      profiles: {
        Row: {
          created_at: string
          display_name: string | null
          email: string | null
          id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_name?: string | null
          email?: string | null
          id: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_name?: string | null
          email?: string | null
          id?: string
          updated_at?: string
        }
        Relationships: []
      }
      project_approval_decisions: {
        Row: {
          comments: string | null
          decided_at: string
          decided_by: string
          decision: Database["public"]["Enums"]["delivery_approval_status"]
          disclaimer_acknowledged: boolean
          file_version_id: string
          id: string
          review_request_id: string
        }
        ComputedFields: never
        Insert: {
          comments?: string | null
          decided_at?: string
          decided_by: string
          decision: Database["public"]["Enums"]["delivery_approval_status"]
          disclaimer_acknowledged: boolean
          file_version_id: string
          id?: string
          review_request_id: string
        }
        Update: {
          comments?: string | null
          decided_at?: string
          decided_by?: string
          decision?: Database["public"]["Enums"]["delivery_approval_status"]
          disclaimer_acknowledged?: boolean
          file_version_id?: string
          id?: string
          review_request_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_approval_decisions_file_version_id_fkey"
            columns: ["file_version_id"]
            isOneToOne: false
            referencedRelation: "project_file_versions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "project_approval_decisions_review_request_id_fkey"
            columns: ["review_request_id"]
            isOneToOne: true
            referencedRelation: "project_review_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "project_approval_decisions_review_version_fk"
            columns: ["review_request_id", "file_version_id"]
            isOneToOne: false
            referencedRelation: "project_review_requests"
            referencedColumns: ["id", "file_version_id"]
          },
        ]
      }
      project_assignments: {
        Row: {
          assigned_by: string | null
          created_at: string
          id: string
          project_id: string
          role: Database["public"]["Enums"]["org_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          assigned_by?: string | null
          created_at?: string
          id?: string
          project_id: string
          role: Database["public"]["Enums"]["org_role"]
          user_id: string
        }
        Update: {
          assigned_by?: string | null
          created_at?: string
          id?: string
          project_id?: string
          role?: Database["public"]["Enums"]["org_role"]
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_assignments_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_billing_links: {
        Row: {
          created_at: string
          created_by: string
          id: string
          label: string
          project_id: string
          status: string
          url: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          id?: string
          label: string
          project_id: string
          status?: string
          url: string
        }
        Update: {
          created_at?: string
          created_by?: string
          id?: string
          label?: string
          project_id?: string
          status?: string
          url?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_billing_links_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_file_versions: {
        Row: {
          checksum_sha256: string | null
          created_at: string
          id: string
          mime_type: string
          original_filename: string
          project_file_id: string
          size_bytes: number
          storage_path: string
          uploaded_by: string
          version_number: number
        }
        ComputedFields: never
        Insert: {
          checksum_sha256?: string | null
          created_at?: string
          id?: string
          mime_type: string
          original_filename: string
          project_file_id: string
          size_bytes: number
          storage_path: string
          uploaded_by: string
          version_number: number
        }
        Update: {
          checksum_sha256?: string | null
          created_at?: string
          id?: string
          mime_type?: string
          original_filename?: string
          project_file_id?: string
          size_bytes?: number
          storage_path?: string
          uploaded_by?: string
          version_number?: number
        }
        Relationships: [
          {
            foreignKeyName: "project_file_versions_project_file_id_fkey"
            columns: ["project_file_id"]
            isOneToOne: false
            referencedRelation: "project_files"
            referencedColumns: ["id"]
          },
        ]
      }
      project_files: {
        Row: {
          created_at: string
          created_by: string
          current_version_number: number
          description: string | null
          id: string
          project_id: string
          title: string
          updated_at: string
          visibility: Database["public"]["Enums"]["delivery_visibility"]
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          current_version_number?: number
          description?: string | null
          id?: string
          project_id: string
          title: string
          updated_at?: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Update: {
          created_at?: string
          created_by?: string
          current_version_number?: number
          description?: string | null
          id?: string
          project_id?: string
          title?: string
          updated_at?: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "project_files_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_input_requests: {
        Row: {
          created_at: string
          due_at: string | null
          id: string
          instructions: string | null
          project_id: string
          requested_by: string
          required: boolean
          response_text: string | null
          status: Database["public"]["Enums"]["delivery_input_status"]
          submitted_at: string | null
          submitted_by: string | null
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          due_at?: string | null
          id?: string
          instructions?: string | null
          project_id: string
          requested_by: string
          required?: boolean
          response_text?: string | null
          status?: Database["public"]["Enums"]["delivery_input_status"]
          submitted_at?: string | null
          submitted_by?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          due_at?: string | null
          id?: string
          instructions?: string | null
          project_id?: string
          requested_by?: string
          required?: boolean
          response_text?: string | null
          status?: Database["public"]["Enums"]["delivery_input_status"]
          submitted_at?: string | null
          submitted_by?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_input_requests_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_internal_notes: {
        Row: {
          author_id: string
          body: string
          created_at: string
          id: string
          project_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          author_id: string
          body: string
          created_at?: string
          id?: string
          project_id: string
          updated_at?: string
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          id?: string
          project_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_internal_notes_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_milestones: {
        Row: {
          completed_at: string | null
          created_at: string
          created_by: string
          description: string | null
          due_at: string | null
          id: string
          position: number
          project_id: string
          status: Database["public"]["Enums"]["delivery_task_status"]
          title: string
          visibility: Database["public"]["Enums"]["delivery_visibility"]
        }
        ComputedFields: never
        Insert: {
          completed_at?: string | null
          created_at?: string
          created_by: string
          description?: string | null
          due_at?: string | null
          id?: string
          position?: number
          project_id: string
          status?: Database["public"]["Enums"]["delivery_task_status"]
          title: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Update: {
          completed_at?: string | null
          created_at?: string
          created_by?: string
          description?: string | null
          due_at?: string | null
          id?: string
          position?: number
          project_id?: string
          status?: Database["public"]["Enums"]["delivery_task_status"]
          title?: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "project_milestones_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_review_requests: {
        Row: {
          created_at: string
          due_at: string | null
          file_version_id: string
          id: string
          project_id: string
          request_message: string | null
          requested_by: string
          status: Database["public"]["Enums"]["delivery_approval_status"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          due_at?: string | null
          file_version_id: string
          id?: string
          project_id: string
          request_message?: string | null
          requested_by: string
          status?: Database["public"]["Enums"]["delivery_approval_status"]
          updated_at?: string
        }
        Update: {
          created_at?: string
          due_at?: string | null
          file_version_id?: string
          id?: string
          project_id?: string
          request_message?: string | null
          requested_by?: string
          status?: Database["public"]["Enums"]["delivery_approval_status"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "project_review_requests_file_version_id_fkey"
            columns: ["file_version_id"]
            isOneToOne: true
            referencedRelation: "project_file_versions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "project_review_requests_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      project_tasks: {
        Row: {
          assigned_to: string | null
          completed_at: string | null
          completed_by: string | null
          created_at: string
          created_by: string
          description: string | null
          due_at: string | null
          id: string
          is_client_action: boolean
          milestone_id: string | null
          project_id: string
          status: Database["public"]["Enums"]["delivery_task_status"]
          title: string
          visibility: Database["public"]["Enums"]["delivery_visibility"]
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          created_by: string
          description?: string | null
          due_at?: string | null
          id?: string
          is_client_action?: boolean
          milestone_id?: string | null
          project_id: string
          status?: Database["public"]["Enums"]["delivery_task_status"]
          title: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Update: {
          assigned_to?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          created_by?: string
          description?: string | null
          due_at?: string | null
          id?: string
          is_client_action?: boolean
          milestone_id?: string | null
          project_id?: string
          status?: Database["public"]["Enums"]["delivery_task_status"]
          title?: string
          visibility?: Database["public"]["Enums"]["delivery_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "project_tasks_milestone_id_fkey"
            columns: ["milestone_id"]
            isOneToOne: false
            referencedRelation: "project_milestones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "project_tasks_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      projects: {
        Row: {
          active_pillars: Database["public"]["Enums"]["trust_pillar"][]
          billing_url: string | null
          created_at: string
          created_by: string | null
          exclusions: string | null
          handoff_notes: string | null
          handoff_summary: string | null
          id: string
          name: string
          objective: string | null
          organization_id: string
          primary_contact_user_id: string | null
          scope_summary: string | null
          start_date: string | null
          status: string
          target_date: string | null
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          active_pillars?: Database["public"]["Enums"]["trust_pillar"][]
          billing_url?: string | null
          created_at?: string
          created_by?: string | null
          exclusions?: string | null
          handoff_notes?: string | null
          handoff_summary?: string | null
          id?: string
          name: string
          objective?: string | null
          organization_id: string
          primary_contact_user_id?: string | null
          scope_summary?: string | null
          start_date?: string | null
          status?: string
          target_date?: string | null
          updated_at?: string | null
        }
        Update: {
          active_pillars?: Database["public"]["Enums"]["trust_pillar"][]
          billing_url?: string | null
          created_at?: string
          created_by?: string | null
          exclusions?: string | null
          handoff_notes?: string | null
          handoff_summary?: string | null
          id?: string
          name?: string
          objective?: string | null
          organization_id?: string
          primary_contact_user_id?: string | null
          scope_summary?: string | null
          start_date?: string | null
          status?: string
          target_date?: string | null
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "projects_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      review_requests: {
        Row: {
          created_at: string
          file_version_id: string
          id: string
          priority: string
          project_id: string
          requested_by: string | null
          status: Database["public"]["Enums"]["approval_status"]
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          file_version_id: string
          id?: string
          priority?: string
          project_id: string
          requested_by?: string | null
          status?: Database["public"]["Enums"]["approval_status"]
        }
        Update: {
          created_at?: string
          file_version_id?: string
          id?: string
          priority?: string
          project_id?: string
          requested_by?: string | null
          status?: Database["public"]["Enums"]["approval_status"]
        }
        Relationships: [
          {
            foreignKeyName: "review_requests_file_version_id_fkey"
            columns: ["file_version_id"]
            isOneToOne: false
            referencedRelation: "file_versions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "review_requests_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      tasks: {
        Row: {
          assigned_to: string | null
          completed_at: string | null
          completed_by: string | null
          created_at: string
          due_date: string | null
          id: string
          is_client_action: boolean
          milestone_id: string | null
          project_id: string
          title: string
          visibility: Database["public"]["Enums"]["item_visibility"]
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          due_date?: string | null
          id?: string
          is_client_action?: boolean
          milestone_id?: string | null
          project_id: string
          title: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Update: {
          assigned_to?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          due_date?: string | null
          id?: string
          is_client_action?: boolean
          milestone_id?: string | null
          project_id?: string
          title?: string
          visibility?: Database["public"]["Enums"]["item_visibility"]
        }
        Relationships: [
          {
            foreignKeyName: "tasks_milestone_id_fkey"
            columns: ["milestone_id"]
            isOneToOne: false
            referencedRelation: "milestones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tasks_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      user_roles: {
        Row: {
          created_at: string
          id: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          role?: Database["public"]["Enums"]["app_role"]
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      accept_organization_invitation: {
        Args: { p_token: string }
        Returns: Json
      }
      add_organization_member: {
        Args: {
          p_organization_id: string
          p_role: Database["public"]["Enums"]["org_role"]
          p_user_id: string
        }
        Returns: string
      }
      can_access_project: { Args: { p_project_id: string }; Returns: boolean }
      can_manage_org: { Args: { p_organization_id: string }; Returns: boolean }
      can_manage_project: { Args: { p_project_id: string }; Returns: boolean }
      can_read_delivery_storage_path: {
        Args: { p_path: string }
        Returns: boolean
      }
      can_upload_delivery_storage_path: {
        Args: { p_path: string }
        Returns: boolean
      }
      complete_client_task: { Args: { p_task_id: string }; Returns: string }
      create_client_organization: {
        Args: { p_name: string; p_slug?: string }
        Returns: string
      }
      create_organization_invitation: {
        Args: {
          p_email: string
          p_organization_id: string
          p_role: Database["public"]["Enums"]["org_role"]
        }
        Returns: {
          expires_at: string
          invitation_id: string
          invitation_token: string
        }[]
      }
      current_org_role: { Args: { p_organization_id: string }; Returns: string }
      delivery_complete_client_task: {
        Args: { p_task_id: string }
        Returns: string
      }
      delivery_create_client_record: {
        Args: {
          p_company?: string
          p_email: string
          p_name: string
          p_organization_id: string
          p_phone?: string
        }
        Returns: string
      }
      delivery_create_review_request: {
        Args: {
          p_file_version_id: string
          p_project_id: string
          p_request_message?: string
        }
        Returns: string
      }
      delivery_finalize_file_version_upload: {
        Args: { p_project_file_version_id: string }
        Returns: boolean
      }
      delivery_get_client_billing_links: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          label: string
          status: string
          url: string
        }[]
      }
      delivery_list_organization_clients: {
        Args: { p_organization_id: string }
        Returns: {
          company: string
          email: string
          id: string
          name: string
          phone: string
        }[]
      }
      delivery_record_client_approval: {
        Args: {
          p_comments?: string
          p_decision: Database["public"]["Enums"]["delivery_approval_status"]
          p_disclaimer_acknowledged?: boolean
          p_review_request_id: string
        }
        Returns: string
      }
      delivery_register_file_version: {
        Args: {
          p_mime_type: string
          p_original_filename: string
          p_project_file_id: string
          p_size_bytes: number
        }
        Returns: {
          id: string
          storage_path: string
          version_number: number
        }[]
      }
      delivery_submit_client_input: {
        Args: { p_request_id: string; p_response_text: string }
        Returns: string
      }
      finalize_delivery_file_version: {
        Args: { p_project_file_id: string; p_version_number: number }
        Returns: boolean
      }
      get_client_billing_links: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          label: string
          status: string
          url: string
        }[]
      }
      grant_platform_admin: {
        Args: { p_reason: string; p_user_id: string }
        Returns: undefined
      }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["app_role"]
          _user_id: string
        }
        Returns: boolean
      }
      has_scoped_project_access: {
        Args: { pid: string; uid: string }
        Returns: boolean
      }
      is_ch_internal_staff: { Args: { uid: string }; Returns: boolean }
      is_org_manager: {
        Args: { org_id: string; uid: string }
        Returns: boolean
      }
      is_org_member: { Args: { p_organization_id: string }; Returns: boolean }
      is_project_client: { Args: { p_project_id: string }; Returns: boolean }
      record_client_approval: {
        Args: {
          p_comments?: string
          p_decision: Database["public"]["Enums"]["delivery_approval_status"]
          p_disclaimer_acknowledged?: boolean
          p_review_request_id: string
        }
        Returns: string
      }
      revoke_organization_invitation: {
        Args: { p_invitation_id: string; p_reason: string }
        Returns: undefined
      }
      revoke_platform_admin: {
        Args: { p_reason: string; p_user_id: string }
        Returns: undefined
      }
      set_organization_internal_status: {
        Args: {
          p_is_ch_internal: boolean
          p_organization_id: string
          p_reason: string
        }
        Returns: undefined
      }
      submit_client_input: {
        Args: { p_request_id: string; p_response_text: string }
        Returns: string
      }
    }
    Enums: {
      app_role: "admin"
      approval_status:
        | "pending"
        | "approved"
        | "changes_requested"
        | "superseded"
      delivery_approval_status:
        | "pending"
        | "approved"
        | "changes_requested"
        | "superseded"
      delivery_input_status:
        | "requested"
        | "submitted"
        | "accepted"
        | "changes_requested"
        | "closed"
      delivery_project_status:
        | "onboarding"
        | "in_progress"
        | "awaiting_client"
        | "in_review"
        | "completed"
        | "on_hold"
        | "archived"
      delivery_task_status: "todo" | "in_progress" | "blocked" | "done"
      delivery_visibility: "client_review" | "owner_prep"
      inquiry_status:
        | "new"
        | "contacted"
        | "scheduled"
        | "completed"
        | "archived"
      item_visibility: "client_review" | "owner_prep"
      org_role:
        | "owner"
        | "team_member"
        | "contractor"
        | "client_admin"
        | "client_contributor"
        | "client_billing"
      trust_pillar: "CODE" | "SHIELD" | "SIGNAL" | "SYSTEM"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: ["admin"],
      approval_status: [
        "pending",
        "approved",
        "changes_requested",
        "superseded",
      ],
      delivery_approval_status: [
        "pending",
        "approved",
        "changes_requested",
        "superseded",
      ],
      delivery_input_status: [
        "requested",
        "submitted",
        "accepted",
        "changes_requested",
        "closed",
      ],
      delivery_project_status: [
        "onboarding",
        "in_progress",
        "awaiting_client",
        "in_review",
        "completed",
        "on_hold",
        "archived",
      ],
      delivery_task_status: ["todo", "in_progress", "blocked", "done"],
      delivery_visibility: ["client_review", "owner_prep"],
      inquiry_status: [
        "new",
        "contacted",
        "scheduled",
        "completed",
        "archived",
      ],
      item_visibility: ["client_review", "owner_prep"],
      org_role: [
        "owner",
        "team_member",
        "contractor",
        "client_admin",
        "client_contributor",
        "client_billing",
      ],
      trust_pillar: ["CODE", "SHIELD", "SIGNAL", "SYSTEM"],
    },
  },
} as const
