export type UserRole = "customer" | "admin";

export type OrderStatus =
  | "Pending"
  | "Confirmed"
  | "Processing"
  | "Packed"
  | "Shipped"
  | "Out for Delivery"
  | "Delivered"
  | "Cancelled";

export type PaymentMethod = "razorpay" | "manual_upi" | "whatsapp";

export type PaymentStatus =
  | "Pending"
  | "Pending Verification"
  | "Paid"
  | "Failed"
  | "Refunded";

export type OrderChannel = "storefront" | "whatsapp";
export type StockReleaseReason = "expired" | "cancelled" | "payment_failed";

export type VerificationAction = "approved" | "rejected";

export interface Profile {
  id: string;
  full_name: string;
  email: string;
  phone: string | null;
  role: UserRole;
  created_at: string;
  updated_at: string;
}

export interface Team {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  image_url: string | null;
  is_active: boolean;
  display_order: number;
  created_at: string;
}

export interface Product {
  id: string;
  team_id: string;
  name: string;
  slug: string;
  description: string | null;
  material: string | null;
  fit: string | null;
  care_instructions: string | null;
  shipping_info: string | null;
  return_info: string | null;
  price: number;
  discount_price: number | null;
  sku: string;
  is_new_arrival: boolean;
  new_arrival_order: number;
  is_featured: boolean;
  featured_order: number;
  is_best_seller: boolean;
  is_demo: boolean;
  is_active: boolean;
  ordered_count: number;
  created_at: string;
  updated_at: string;
  team?: Team;
  images?: ProductImage[];
  sizes?: ProductSize[];
}

export interface ProductImage {
  id: string;
  product_id: string;
  image_url: string;
  display_order: number;
  alt_text: string | null;
}

export type SizeLabel = "S" | "M" | "L" | "XL" | "XXL";

export interface ProductSize {
  id: string;
  product_id: string;
  size: SizeLabel;
  stock: number;
}

export interface CartItem {
  id: string;
  product_id: string;
  size: SizeLabel;
  quantity: number;
  product?: Product;
}

export interface WishlistItem {
  id: string;
  product_id: string;
  created_at: string;
  product?: Product;
}

export interface ShippingAddress {
  full_name: string;
  phone: string;
  email: string;
  address: string;
  area: string;
  city: string;
  state: string;
  pincode: string;
}

export interface Order {
  id: string;
  order_number: string;
  user_id: string;
  status: OrderStatus;
  payment_method: PaymentMethod;
  payment_status: PaymentStatus;
  razorpay_order_id: string | null;
  razorpay_payment_id: string | null;
  upi_transaction_id: string | null;
  /** Legacy column retained by the original migration. */
  upi_utr: string | null;
  order_channel: OrderChannel;
  stock_reserved_at: string | null;
  stock_reservation_expires_at: string | null;
  stock_released_at: string | null;
  stock_release_reason: StockReleaseReason | null;
  payment_rejection_reason: string | null;
  payment_verified_by: string | null;
  payment_verified_at: string | null;
  payment_evidence_id: string | null;

   // Tracking details
  courier_name: string | null;
  tracking_number: string | null;
  tracking_url: string | null;
  
  subtotal: number;
  shipping_fee: number;
  total: number;
  shipping_address: ShippingAddress;
  created_at: string;
  updated_at: string;
  items?: OrderItem[];
}

export interface OrderItem {
  id: string;
  order_id: string;
  product_id: string | null;
  product_name: string;
  product_image: string | null;
  team_name: string | null;
  size: SizeLabel;
  quantity: number;
  unit_price: number;
  subtotal: number;
}

export interface PaymentEvidence {
  id: string;
  order_id: string;
  uploaded_by: string;
  storage_path: string;
  original_filename: string;
  content_type: "image/jpeg" | "image/png" | "image/webp";
  file_size_bytes: number;
  upi_reference: string | null;
  uploaded_at: string;
}

export interface PaymentVerificationEvent {
  id: string;
  order_id: string;
  evidence_id: string | null;
  action: VerificationAction;
  previous_payment_status: PaymentStatus;
  new_payment_status: PaymentStatus;
  reason: string | null;
  actor_id: string;
  created_at: string;
}

export interface PaymentRecord {
  id: string;
  order_id: string;
  provider: string;
  provider_reference: string | null;
  amount: number;
  status: string;
  raw_payload: Record<string, unknown> | null;
  created_at: string;
}

export interface OrderRequest {
  user_id: string;
  idempotency_key: string;
  request_hash: string;
  order_id: string;
  created_at: string;
}

export interface Review {
  id: string;
  user_id: string | null;
  customer_name: string;
  customer_email: string | null;
  rating: number;
  review_text: string;
  display_order: number;
  is_visible: boolean;
  status: "pending" | "approved" | "rejected";
  created_at: string;
  updated_at: string;
}

export interface StoreSettings {
  id: string;
  brand_name: string;
  tagline: string;
  phone: string;
  email: string;
  instagram: string;
  facebook: string;
  whatsapp: string;
  upi_id: string;
  upi_qr_url: string | null;
  upi_payee_name: string;
  primary_color: string;
  accent_color: string;
  shipping_info: string;
  return_info: string;
  shipping_fee: number;
  free_shipping_threshold: number;
  updated_at: string;
}

// Minimal Supabase generated-types shape used by the client.
// Extend this via `supabase gen types typescript` once your project is linked.
export interface Database {
  public: {
    Tables: {
      profiles: { Row: Profile; Insert: Partial<Profile>; Update: Partial<Profile> };
      teams: { Row: Team; Insert: Partial<Team>; Update: Partial<Team> };
      products: { Row: Product; Insert: Partial<Product>; Update: Partial<Product> };
      product_images: { Row: ProductImage; Insert: Partial<ProductImage>; Update: Partial<ProductImage> };
      product_sizes: { Row: ProductSize; Insert: Partial<ProductSize>; Update: Partial<ProductSize> };
      carts: { Row: any; Insert: any; Update: any };
      cart_items: { Row: CartItem; Insert: Partial<CartItem>; Update: Partial<CartItem> };
      wishlists: { Row: WishlistItem; Insert: Partial<WishlistItem>; Update: Partial<WishlistItem> };
      orders: { Row: Order; Insert: Partial<Order>; Update: Partial<Order> };
      order_items: { Row: OrderItem; Insert: Partial<OrderItem>; Update: Partial<OrderItem> };
      payments: { Row: PaymentRecord; Insert: Partial<PaymentRecord>; Update: Partial<PaymentRecord> };
      payment_evidence: { Row: PaymentEvidence; Insert: Partial<PaymentEvidence>; Update: Partial<PaymentEvidence> };
      payment_verification_events: { Row: PaymentVerificationEvent; Insert: Partial<PaymentVerificationEvent>; Update: Partial<PaymentVerificationEvent> };
      order_requests: { Row: OrderRequest; Insert: Partial<OrderRequest>; Update: Partial<OrderRequest> };
      reviews: { Row: Review; Insert: Partial<Review>; Update: Partial<Review> };
      store_settings: { Row: StoreSettings; Insert: Partial<StoreSettings>; Update: Partial<StoreSettings> };
    };
    Functions: {
      admin_verify_manual_upi_payment: {
        Args: { p_order_id: string; p_action: VerificationAction; p_reason?: string | null; p_evidence_id?: string | null };
        Returns: Order;
      };
      create_order_atomic: {
        Args: { p_user_id: string; p_idempotency_key: string; p_items: unknown; p_shipping_address: ShippingAddress; p_payment_method: PaymentMethod; p_request_hash: string; p_upi_transaction_id?: string | null; p_order_channel?: OrderChannel };
        Returns: Record<string, unknown>;
      };
      release_order_stock: {
        Args: { p_order_id: string; p_reason: StockReleaseReason };
        Returns: Record<string, unknown>;
      };
      release_expired_order_stock: {
        Args: { p_limit?: number };
        Returns: Record<string, unknown>;
      };
      confirm_whatsapp_order_atomic: { Args: { p_order_id: string }; Returns: Order };
    };
  };
}
